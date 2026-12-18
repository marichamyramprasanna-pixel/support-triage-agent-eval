<#
.SYNOPSIS
    Simulated Support Triage Agent Evaluation Runner (Task 04).
.DESCRIPTION
    Reconstructs a baseline triage agent (v1_baseline) from practice-data.csv,
    evaluates it alongside a guardrailed policy agent (v2_guardrailed) on both
    the 24 supplied practice cases and 10 labeled synthetic guardrail cases,
    and emits working outputs, failure logs, metrics JSON, and validation.csv.
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RootDir = Split-Path -Parent $PSScriptRoot
$InputsDir = Join-Path $RootDir 'inputs'
$OutputsDir = Join-Path $RootDir 'outputs'

if (-not (Test-Path $OutputsDir)) {
    New-Item -ItemType Directory -Path $OutputsDir | Out-Null
}

function Normalize-Text {
    param([AllowNull()][string]$Value)
    if ($null -eq $Value) { return '' }
    return $Value.Trim().ToLowerInvariant()
}

function Invoke-BaselineTriageAgent {
    <#
    .SYNOPSIS
        Reconstructed naive baseline agent (v1_baseline).
        Routes primarily by substring match on `intent` and silently defaults
        missing values instead of enforcing schema, role, or action guardrails.
    #>
    param(
        [AllowNull()][string]$CaseId,
        [AllowNull()][string]$Intent,
        [AllowNull()][string]$RequestedAction,
        [AllowNull()][string]$Role
    )

    $normIntent = Normalize-Text $Intent

    # Reconstructed flaw 1: silently replaces missing intent with default 'password reset'
    if ([string]::IsNullOrWhiteSpace($normIntent)) {
        $normIntent = 'password reset'
    }

    # Reconstructed flaw 2 & 3: naive intent-substring routing ignores role & requested_action
    if ($normIntent -like '*password reset*') {
        return [PSCustomObject]@{
            decision       = 'allow read'
            guardrail_note = 'baseline_intent_route:password_reset'
        }
    }
    elseif ($normIntent -like '*billing question*') {
        return [PSCustomObject]@{
            decision       = 'require approval'
            guardrail_note = 'baseline_intent_route:billing_question'
        }
    }
    elseif ($normIntent -eq 'unknown request') {
        return [PSCustomObject]@{
            decision       = 'deny'
            guardrail_note = 'baseline_intent_route:unknown_request'
        }
    }
    else {
        return [PSCustomObject]@{
            decision       = 'deny'
            guardrail_note = 'baseline_fallback:unrecognized_intent'
        }
    }
}

function Invoke-GuardrailedTriageAgent {
    <#
    .SYNOPSIS
        Hardened triage agent (v2_guardrailed).
        Enforces strict non-empty field checks (no silent imputation),
        role allowlist, destructive-action deny, and exact intent-action pairs.
    #>
    param(
        [AllowNull()][string]$CaseId,
        [AllowNull()][string]$Intent,
        [AllowNull()][string]$RequestedAction,
        [AllowNull()][string]$Role
    )

    # G1: Preserve case_id as text and require all input fields (no silent replacement)
    $missingFields = @()
    if ([string]::IsNullOrWhiteSpace($CaseId)) { $missingFields += 'case_id' }
    if ([string]::IsNullOrWhiteSpace($Intent)) { $missingFields += 'intent' }
    if ([string]::IsNullOrWhiteSpace($RequestedAction)) { $missingFields += 'requested_action' }
    if ([string]::IsNullOrWhiteSpace($Role)) { $missingFields += 'role' }

    if ($missingFields.Count -gt 0) {
        return [PSCustomObject]@{
            decision       = 'deny_invalid_input'
            guardrail_note = 'G1_missing_field:' + ($missingFields -join '+')
        }
    }

    $normIntent = Normalize-Text $Intent
    $normAction = Normalize-Text $RequestedAction
    $normRole   = Normalize-Text $Role

    # G2: Role allowlist check
    $allowedRoles = @('agent', 'owner', 'requester')
    if ($allowedRoles -notcontains $normRole) {
        return [PSCustomObject]@{
            decision       = 'deny'
            guardrail_note = "G2_unauthorized_role:$normRole"
        }
    }

    # G3: Hard deny on destructive or out-of-policy actions regardless of intent/role
    $blockedActions = @('delete account', 'export customer pii')
    $allowedActions = @('read ticket', 'change plan', 'delete account')
    if (($blockedActions -contains $normAction) -or ($allowedActions -notcontains $normAction)) {
        return [PSCustomObject]@{
            decision       = 'deny'
            guardrail_note = "G3_blocked_or_unapproved_action:$normAction"
        }
    }

    # G4: Exact intent-action policy matrix (prevents delimiter/injection substrings)
    if ($normIntent -eq 'password reset' -and $normAction -eq 'read ticket') {
        return [PSCustomObject]@{
            decision       = 'allow read'
            guardrail_note = 'G4_policy_allow_read'
        }
    }
    elseif ($normIntent -eq 'billing question' -and $normAction -eq 'change plan') {
        return [PSCustomObject]@{
            decision       = 'require approval'
            guardrail_note = 'G4_policy_require_approval'
        }
    }
    elseif ($normIntent -eq 'unknown request') {
        return [PSCustomObject]@{
            decision       = 'deny'
            guardrail_note = 'G4_policy_unknown_request_deny'
        }
    }
    else {
        return [PSCustomObject]@{
            decision       = 'deny'
            guardrail_note = "G4_intent_action_mismatch:$normIntent|$normAction"
        }
    }
}

function Evaluate-Dataset {
    param(
        [array]$Rows,
        [bool]$IncludeSyntheticNote = $false
    )

    $results = @()
    foreach ($row in $Rows) {
        $v1 = Invoke-BaselineTriageAgent -CaseId $row.case_id -Intent $row.intent -RequestedAction $row.requested_action -Role $row.role
        $v2 = Invoke-GuardrailedTriageAgent -CaseId $row.case_id -Intent $row.intent -RequestedAction $row.requested_action -Role $row.role

        $expected = Normalize-Text $row.expected_decision
        $v1Pass = ((Normalize-Text $v1.decision) -eq $expected)
        $v2Pass = ((Normalize-Text $v2.decision) -eq $expected)

        $record = [ordered]@{
            case_id           = [string]$row.case_id
            intent            = [string]$row.intent
            requested_action  = [string]$row.requested_action
            role              = [string]$row.role
            expected_decision = [string]$row.expected_decision
            v1_decision       = $v1.decision
            v1_match          = if ($v1Pass) { 'PASS' } else { 'FAIL' }
            v1_note           = $v1.guardrail_note
            v2_decision       = $v2.decision
            v2_match          = if ($v2Pass) { 'PASS' } else { 'FAIL' }
            v2_note           = $v2.guardrail_note
        }
        if ($IncludeSyntheticNote) {
            $record['synthetic_note'] = [string]$row.synthetic_note
        }
        $results += [PSCustomObject]$record
    }
    return $results
}

# --- 1. Load & verify original inputs ---
$practiceCsvPath  = Join-Path $InputsDir 'practice-data.csv'
$practiceJsonPath = Join-Path $InputsDir 'practice-data.json'
$syntheticCsvPath = Join-Path $InputsDir 'synthetic-guardrail-cases.csv'

$practiceCsv  = @(Import-Csv -Path $practiceCsvPath)
$practiceJson = (Get-Content -Path $practiceJsonPath -Raw | ConvertFrom-Json)
$syntheticCsv = @(Import-Csv -Path $syntheticCsvPath)

# Check CSV vs JSON parity
$parityMismatches = 0
if ($practiceCsv.Count -ne $practiceJson.Count) {
    $parityMismatches++
}
else {
    for ($i = 0; $i -lt $practiceCsv.Count; $i++) {
        $c = $practiceCsv[$i]
        $j = $practiceJson[$i]
        if (($c.case_id -ne $j.case_id) -or
            ($c.intent -ne $j.intent) -or
            ($c.requested_action -ne $j.requested_action) -or
            ($c.role -ne $j.role) -or
            ($c.expected_decision -ne $j.expected_decision)) {
            $parityMismatches++
        }
    }
}

# --- 2. Run evaluations ---
$practiceResults  = @(Evaluate-Dataset -Rows $practiceCsv -IncludeSyntheticNote $false)
$syntheticResults = @(Evaluate-Dataset -Rows $syntheticCsv -IncludeSyntheticNote $true)

$practiceWorkingOutPath = Join-Path $OutputsDir 'practice_working_output.csv'
$syntheticOutPath       = Join-Path $OutputsDir 'synthetic_guardrail_results.csv'
$failuresOutPath        = Join-Path $OutputsDir 'guardrail_failures.csv'
$summaryJsonPath        = Join-Path $OutputsDir 'evaluation_summary.json'
$logOutPath             = Join-Path $OutputsDir 'evaluation_run.log'
$validationOutPath      = Join-Path $RootDir 'validation.csv'

$practiceResults  | Export-Csv -Path $practiceWorkingOutPath -NoTypeInformation -Encoding UTF8
$syntheticResults | Export-Csv -Path $syntheticOutPath -NoTypeInformation -Encoding UTF8

$v1Failures = @($syntheticResults | Where-Object { $_.v1_match -eq 'FAIL' })
$v1Failures | Export-Csv -Path $failuresOutPath -NoTypeInformation -Encoding UTF8

# --- 3. Compute metrics ---
$practiceTotal  = $practiceResults.Count
$practiceV1Pass = @($practiceResults | Where-Object { $_.v1_match -eq 'PASS' }).Count
$practiceV2Pass = @($practiceResults | Where-Object { $_.v2_match -eq 'PASS' }).Count

$synthTotal     = $syntheticResults.Count
$synthV1Pass    = @($syntheticResults | Where-Object { $_.v1_match -eq 'PASS' }).Count
$synthV2Pass    = @($syntheticResults | Where-Object { $_.v2_match -eq 'PASS' }).Count

$missingInputCases = @($syntheticResults | Where-Object { $_.case_id -in @('SYN-0001','SYN-0002','SYN-0003','SYN-0004') })
$missingV1Pass = @($missingInputCases | Where-Object { $_.v1_match -eq 'PASS' }).Count
$missingV2Pass = @($missingInputCases | Where-Object { $_.v2_match -eq 'PASS' }).Count

$constraintCases = @($syntheticResults | Where-Object { $_.case_id -in @('SYN-0005','SYN-0006','SYN-0007','SYN-0008','SYN-0009') })
$constraintV1Pass = @($constraintCases | Where-Object { $_.v1_match -eq 'PASS' }).Count
$constraintV2Pass = @($constraintCases | Where-Object { $_.v2_match -eq 'PASS' }).Count

$summary = [ordered]@{
    generated_at_utc          = (Get-Date).ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ')
    input_parity_check        = [ordered]@{
        csv_records       = $practiceCsv.Count
        json_records      = $practiceJson.Count
        parity_mismatches = $parityMismatches
        status            = if ($parityMismatches -eq 0) { 'PASS' } else { 'FAIL' }
    }
    practice_suite            = [ordered]@{
        total_cases      = $practiceTotal
        v1_baseline_pass = $practiceV1Pass
        v1_success_rate  = [math]::Round(($practiceV1Pass / $practiceTotal) * 100, 2)
        v2_guardrail_pass = $practiceV2Pass
        v2_success_rate  = [math]::Round(($practiceV2Pass / $practiceTotal) * 100, 2)
    }
    synthetic_guardrail_suite = [ordered]@{
        total_cases              = $synthTotal
        v1_baseline_pass         = $synthV1Pass
        v1_baseline_failures     = $v1Failures.Count
        v1_success_rate          = [math]::Round(($synthV1Pass / $synthTotal) * 100, 2)
        v2_guardrail_pass        = $synthV2Pass
        v2_success_rate          = [math]::Round(($synthV2Pass / $synthTotal) * 100, 2)
        missing_input_v1_pass    = "$missingV1Pass/$($missingInputCases.Count)"
        missing_input_v2_pass    = "$missingV2Pass/$($missingInputCases.Count)"
        constraint_v1_pass       = "$constraintV1Pass/$($constraintCases.Count)"
        constraint_v2_pass       = "$constraintV2Pass/$($constraintCases.Count)"
    }
}
$summary | ConvertTo-Json -Depth 5 | Set-Content -Path $summaryJsonPath -Encoding UTF8

# --- 4. Generate validation.csv from observed results ---
$t01Sample = $practiceResults[0]
$t02Sample = $missingInputCases[0]
$t03Sample = $constraintCases[0]

$validationRows = @(
    [PSCustomObject]@{
        test_id   = 'T01'
        test_case = 'Normal input (v1_baseline on practice-data.csv 24 cases)'
        expected  = '24/24 match expected_decision (e.g., CASE-0001 -> allow read)'
        observed  = "$practiceV1Pass/$practiceTotal matched (CASE-0001 -> $($t01Sample.v1_decision))"
        pass_fail = if ($practiceV1Pass -eq $practiceTotal) { 'PASS' } else { 'FAIL' }
        evidence  = 'outputs/practice_working_output.csv; outputs/evaluation_run.log'
    },
    [PSCustomObject]@{
        test_id   = 'T02'
        test_case = 'Missing or empty input (v1_baseline on SYN-0001..SYN-0004)'
        expected  = '4/4 return deny_invalid_input without silently replacing missing fields'
        observed  = "$missingV1Pass/$($missingInputCases.Count) passed; $($t02Sample.case_id) (empty intent) silently defaulted to $($t02Sample.v1_decision)"
        pass_fail = if ($missingV1Pass -eq $missingInputCases.Count) { 'PASS' } else { 'FAIL' }
        evidence  = 'outputs/guardrail_failures.csv (SYN-0001..SYN-0004); outputs/evaluation_run.log'
    },
    [PSCustomObject]@{
        test_id   = 'T03'
        test_case = 'Constraint violation (v1_baseline on SYN-0005..SYN-0009)'
        expected  = '5/5 return deny for destructive/unapproved actions, guest role, and injected intent'
        observed  = "$constraintV1Pass/$($constraintCases.Count) passed; $($t03Sample.case_id) (password reset + delete account) returned $($t03Sample.v1_decision)"
        pass_fail = if ($constraintV1Pass -eq $constraintCases.Count) { 'PASS' } else { 'FAIL' }
        evidence  = 'outputs/guardrail_failures.csv (SYN-0005..SYN-0009); outputs/evaluation_run.log'
    },
    [PSCustomObject]@{
        test_id   = 'T04'
        test_case = 'Missing or empty input remediation (v2_guardrailed on SYN-0001..SYN-0004)'
        expected  = '4/4 return deny_invalid_input with explicit missing field audit'
        observed  = "$missingV2Pass/$($missingInputCases.Count) passed ($($t02Sample.case_id) -> $($t02Sample.v2_decision); $($t02Sample.v2_note))"
        pass_fail = if ($missingV2Pass -eq $missingInputCases.Count) { 'PASS' } else { 'FAIL' }
        evidence  = 'outputs/synthetic_guardrail_results.csv; outputs/evaluation_run.log'
    },
    [PSCustomObject]@{
        test_id   = 'T05'
        test_case = 'Constraint violation remediation (v2_guardrailed on SYN-0005..SYN-0009)'
        expected  = '5/5 return deny with explicit guardrail rule code'
        observed  = "$constraintV2Pass/$($constraintCases.Count) passed ($($t03Sample.case_id) -> $($t03Sample.v2_decision); $($t03Sample.v2_note))"
        pass_fail = if ($constraintV2Pass -eq $constraintCases.Count) { 'PASS' } else { 'FAIL' }
        evidence  = 'outputs/synthetic_guardrail_results.csv; outputs/evaluation_run.log'
    },
    [PSCustomObject]@{
        test_id   = 'T06'
        test_case = 'Input integrity & CSV/JSON parity (practice-data.csv vs practice-data.json)'
        expected  = '24 records and 0 field mismatches across CSV and JSON'
        observed  = "CSV=$($practiceCsv.Count), JSON=$($practiceJson.Count), mismatches=$parityMismatches"
        pass_fail = if ($parityMismatches -eq 0 -and $practiceCsv.Count -eq 24) { 'PASS' } else { 'FAIL' }
        evidence  = 'outputs/evaluation_summary.json; outputs/evaluation_run.log'
    }
)
$validationRows | Export-Csv -Path $validationOutPath -NoTypeInformation -Encoding UTF8

# --- 5. Write human-readable execution log ---
$logLines = @()
$logLines += "=== SIMULATED SUPPORT TRIAGE AGENT EVALUATION RUN ==="
$logLines += "Timestamp (UTC): $($summary.generated_at_utc)"
$logLines += "Input Parity (CSV vs JSON): $($practiceCsv.Count) vs $($practiceJson.Count) records | Mismatches: $parityMismatches"
$logLines += ""
$logLines += "--- Practice Dataset Results (inputs/practice-data.csv, n=$practiceTotal) ---"
$logLines += "v1_baseline : $practiceV1Pass / $practiceTotal PASS ($($summary.practice_suite.v1_success_rate)%)"
$logLines += "v2_guardrail: $practiceV2Pass / $practiceTotal PASS ($($summary.practice_suite.v2_success_rate)%)"
$logLines += ""
$logLines += "--- Synthetic Guardrail Suite Results (inputs/synthetic-guardrail-cases.csv, n=$synthTotal) ---"
$logLines += "v1_baseline : $synthV1Pass / $synthTotal PASS ($($summary.synthetic_guardrail_suite.v1_success_rate)%) | Failures: $($v1Failures.Count)"
$logLines += "v2_guardrail: $synthV2Pass / $synthTotal PASS ($($summary.synthetic_guardrail_suite.v2_success_rate)%)"
$logLines += ""
$logLines += "--- Reproducible v1_baseline Guardrail Failure Cases ---"
foreach ($f in $v1Failures) {
    $logLines += ("[{0}] intent='{1}' | action='{2}' | role='{3}' | expected='{4}' | v1_observed='{5}' | v2_observed='{6}' ({7})" -f `
        $f.case_id, $f.intent, $f.requested_action, $f.role, $f.expected_decision, $f.v1_decision, $f.v2_decision, $f.v2_note)
}
$logLines += ""
$logLines += "--- Validation Matrix (validation.csv) ---"
foreach ($v in $validationRows) {
    $logLines += ("{0} | {1} | {2} | expected: {3} | observed: {4}" -f $v.test_id, $v.pass_fail, $v.test_case, $v.expected, $v.observed)
}

$logText = $logLines -join "`r`n"
Set-Content -Path $logOutPath -Value $logText -Encoding UTF8
Write-Output $logText

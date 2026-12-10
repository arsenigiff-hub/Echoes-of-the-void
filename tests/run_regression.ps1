param(
	[string]$Godot = "D:\Godot_v4.7.2-stable_win64.exe",
	[string]$Project = (Split-Path $PSScriptRoot -Parent)
)

# Permanent headless tests for the slimmed-down game (menu, intro, new shuttle).
# The old ship's tests live in D:\Echoes-of-the-void-main_old_ship\tests.
$tests = @("test_shuttle_blockout.gd", "test_game_flow.gd", "test_shuttle_eva.gd", "test_eva_nightmare.gd", "test_earth_intro.gd", "test_solar_repair.gd", "test_first_signal.gd", "test_audio_scenes.gd", "test_oxygen_hand_clearance.gd", "test_antenna_repair.gd", "test_antenna_hand_clearance.gd", "test_drive_recovery.gd", "test_final_space.gd", "test_full_game_records.gd", "test_full_story.gd", "test_guidance.gd", "test_readability_mask.gd", "test_settings.gd", "test_difficulty.gd", "test_nav_buffer.gd")

$failed = @()
foreach ($test in $tests) {
	$name = [System.IO.Path]::GetFileNameWithoutExtension($test)
	$out = Join-Path $env:TEMP "echoes_$name.out.log"
	$err = Join-Path $env:TEMP "echoes_$name.err.log"
	$process = Start-Process -FilePath $Godot -ArgumentList @(
		"--headless", "--path", $Project, "--script", "res://tests/$test"
	) -WindowStyle Hidden -RedirectStandardOutput $out -RedirectStandardError $err -PassThru -Wait
	if ($process.ExitCode -eq 0) {
		Write-Host "PASS $test"
	} else {
		Write-Host "FAIL $test (exit $($process.ExitCode))"
		Get-Content $out | Select-Object -Last 8
		$failed += $test
	}
}

if ($failed.Count -gt 0) {
	Write-Host "REGRESSION_FAILED: $($failed -join ', ')"
	exit 1
}
Write-Host "REGRESSION_OK: $($tests.Count) tests"
exit 0

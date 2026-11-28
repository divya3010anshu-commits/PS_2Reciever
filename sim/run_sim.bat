@echo off
setlocal

REM Navigate to project root (PS2_Keyboard_Receiver\)
cd /d "%~dp0.."

REM Fallback to common Windows Icarus Verilog install locations if not in PATH
where iverilog >nul 2>&1
if errorlevel 1 (
    if exist "%LOCALAPPDATA%\iverilog\app\bin\iverilog.exe" (
        set "PATH=%LOCALAPPDATA%\iverilog\app\bin;%LOCALAPPDATA%\iverilog\app\gtkwave\bin;%PATH%"
    ) else if exist "C:\iverilog\bin\iverilog.exe" (
        set "PATH=C:\iverilog\bin;C:\iverilog\gtkwave\bin;%PATH%"
    )
)

if not exist sim mkdir sim
if not exist waves mkdir waves

echo [1/2] Compiling RTL and Testbench with Icarus Verilog (SystemVerilog-2012)...
iverilog -g2012 -Wall -o sim\sim.out ^
    rtl\ps2_synchronizer.sv ^
    rtl\ps2_frame_validator.sv ^
    rtl\ps2_event_decoder.sv ^
    rtl\ps2_receiver.sv ^
    tb\tb_ps2_receiver.sv
if errorlevel 1 (
    echo [ERROR] Compilation failed!
    exit /b 1
)

echo [2/2] Running simulation with vvp...
vvp sim\sim.out
if errorlevel 1 (
    echo [ERROR] Simulation failed!
    exit /b 1
)

echo.
echo Waveform saved to: %CD%\waves\ps2_receiver.vcd
echo To view in GTKWave, run:
echo   gtkwave waves\ps2_receiver.vcd waves\ps2_receiver.gtkw

endlocal

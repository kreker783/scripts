# import ctypes
import subprocess
import os
import time

# def is_admin() -> bool:
#     try:
#         return ctypes.windll.shell32.IsUserAnAdmin()
#     except Exception:
#         return False

def windows_update():
    subprocess.run(
        [
            "powershell",
            "-NoProfile",
            "-ExecutionPolicy",
            "Bypass",
            "-Command",
            "Install-PackageProvider -Name NuGet -Force -Scope AllUsers | Out-Null;"
            "Import-PackageProvider -Name NuGet -Force;"
            "Install-Module -Name Microsoft.WinGet.Client -Force -Repository PSGallery | Out-Null;"
            "Repair-WinGetPackageManager -Latest;"
            # "Set-Service -Name wuauserv -StartupType Manual;"
            # "Start-Service -Name wuauserv;"
            "Set-PSRepository -Name PSGallery -InstallationPolicy Trusted; "
            "if (-not (Get-Module -ListAvailable PSWindowsUpdate)) "
            "{ Install-Module PSWindowsUpdate -Force -Scope AllUsers }; "
            "Import-Module PSWindowsUpdate; "
            "Get-WindowsUpdate -AcceptAll -Install -IgnoreReboot",
        ]
    )

def store_update():
    subprocess.run(
        [
            "powershell",
            "-NoProfile",
            "-ExecutionPolicy",
            "Bypass",
            "-Command",
            "Get-CimInstance -Namespace 'Root\\cimv2\\mdm\\dmmap' "
            "-ClassName 'MDM_EnterpriseModernAppManagement_AppManagement01' "
            "| Invoke-CimMethod -MethodName UpdateScanMethod",
        ],
        capture_output=True, text=True
    )

    time.sleep(10)

    subprocess.run(
        [
            "winget", "upgrade", "--all",
            "--include-unknown",
            "--silent",
            "--accept-source-agreements",
            "--accept-package-agreements",
        ],
        capture_output=True, text=True,
    )

def hp_update():
    working_dir = os.path.dirname(os.path.abspath(__file__))
    path_to_hpia = os.path.normpath(os.path.join(os.environ["HPIA_PATH"], "HP", "HPImageAssistant.exe"))   

    if not os.path.exists(path_to_hpia):
        print(f"HP Image Assistant not found at {path_to_hpia}. Skipping HP update.")
        exit(1)

    subprocess.run(
        [
            path_to_hpia,
            "/Operation:Analyze",
            "/Action:Install",
            "/Selection:All",
            "/Category:All",
            # "/Silent",
            "/Noninteractive",
        ], 
        stdout=subprocess.DEVNULL
    )

def main():
    # if not is_admin():
    #     print("This script must be run as an administrator.")
    #     return

    print("Starting Windows Update...")
    windows_update()

    print("Starting Microsoft Store Update...")
    try:
        store_update()
    except Exception as e:
        print(f"An error occurred during Microsoft Store update: {e}")

    print("Starting HP Update...")
    hp_update()

    input("\nPress Enter to exit...")


if __name__ == "__main__":
    main()
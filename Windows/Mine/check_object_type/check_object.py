import subprocess
import uuid
import json

class PowerShellSession:
    def __init__(self):
        self.proc = subprocess.Popen(
            ["powershell", "-NoLogo", "-NoExit", "-Command", "-"],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            bufsize=1,
        )

    def run(self, command: str) -> str:
        marker = f"__END_{uuid.uuid4().hex}__"
        self.proc.stdin.write(command + "\n")
        self.proc.stdin.write(f'Write-Output "{marker}"\n')
        self.proc.stdin.flush()

        output_lines = []
        for line in self.proc.stdout:
            if line.strip() == marker:
                break
            output_lines.append(line)
        return "".join(output_lines)

    def close(self):
        try:
            self.proc.stdin.write("exit\n")
            self.proc.stdin.flush()
        except (BrokenPipeError, OSError):
            pass
        self.proc.wait()


def get_object():
    object_name = input("Provide name: ")
    return object_name

def check_ad(object_name):
    ps = PowerShellSession()
    output = ps.run(f"Get-ADObject -LDAPFilter "
        f"\"(|(name={object_name})(samaccountname={object_name})(mail={object_name})(displayName={object_name})(proxyAddresses=smtp:{object_name}))\" "
        "-Properties mail,distinguishedName | "
        "Select-Object Name,mail,distinguishedName | ConvertTo-Json -Compress")
    ps.close()

    if not output.strip():
        print(f"Object '{object_name}' not found in Active Directory.\n")
        print(f"Details {output}\n")
        return None
    else:
        print(f"Object '{object_name}' found in Active Directory.")
        try:
            output_json = json.loads(output)
            return output_json
        except Exception as e:
            print(f"Details not available. {e}\n")
            return None

def main():
    object_name = get_object()

    result = check_ad(object_name)

    if result is None:
        print(f"Object '{object_name}' not found in Active Directory.\n")
    else:
        print(f"\n Name: {result['Name']}\n Mail: {result.get('mail', 'N/A')}\n Distinguished Name: {result['distinguishedName']}\n")

    input("Press Enter to exit...")

if __name__ == "__main__":
    main()
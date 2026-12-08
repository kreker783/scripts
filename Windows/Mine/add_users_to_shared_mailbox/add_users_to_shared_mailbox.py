import subprocess
import sys
import uuid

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

def get_mailbox():
    mailbox = input("Provide mailbox: ")
    return mailbox

def get_users():
    users = input("Provide list of users (space separated): ").split(" ")
    return users

def existing_users(mailbox, ps: PowerShellSession):
    command = f"Get-MailboxPermission -Identity {mailbox} | Where-Object {{ $_.AccessRights -contains 'FullAccess' }} | Select-Object -ExpandProperty User"
    output = ps.run(command)
    users = [line.strip() for line in output.splitlines() if line.strip()]
    return users

def check_users(mailbox, ps: PowerShellSession):
    existing = existing_users(mailbox, ps)

    print(f"Existing users with FullAccess to {mailbox}: {existing}")
    return None 

def add_users(mailbox, ps: PowerShellSession):
    users = get_users()
    print(f"Adding {users} to {mailbox}")

    for user in users:
        ps.run(f"Add-MailboxPermission -Identity {mailbox} -User {user} -AccessRights FullAccess -InheritanceType All")
        ps.run(f"Add-RecipientPermission -Identity {mailbox} -Trustee {user} -AccessRights SendAs -Confirm:$false")

    print("Done!")
    return None

def remove_users(mailbox, ps: PowerShellSession):
    users = get_users()
    print(f"Removing {users} from {mailbox}")

    for user in users:
        ps.run(f"Remove-MailboxPermission -Identity {mailbox} -User {user} -AccessRights FullAccess -InheritanceType All -Confirm:$false")
        ps.run(f"Remove-RecipientPermission -Identity {mailbox} -Trustee {user} -AccessRights SendAs -Confirm:$false")

    print("Done!")
    return None

def main():
    ps = PowerShellSession()

    ps.run("Connect-ExchangeOnline -DisableWAM")
    
    mailbox = None

    while True:
        choice = input(
                    "\nWhat do you want to do?\n"
                    "  (1) Get users in the mailbox\n"
                    "  (2) Add users to shared mailbox\n"
                    "  (3) Remove users from shared mailbox\n"
                    "  (4) Change mailbox\n"
                    "  (q) Quit\n"
                    "> "
                ).strip().lower()

        if choice == "q":
            break
        
        if choice not in ["1", "2", "3", "4"]:
            print("Invalid choice, try again.")
            continue

        if choice == "4" or mailbox is None:
            mailbox = get_mailbox()
            if choice == "4":
                continue  

        if choice == "1":
            check_users(mailbox, ps)
        elif choice == "2":
            add_users(mailbox, ps)
        elif choice == "3":
            remove_users(mailbox, ps)

    input("\nPress Enter to exit...")

    ps.run("Disconnect-ExchangeOnline -Confirm:$false")
    ps.close()

    sys.exit(0)


if __name__ == "__main__":
    main()

    # mailbox = get_mailbox()
        # users = get_users()
        # existing = existing_users(mailbox, ps)
        # print(f"Existing users with FullAccess to {mailbox}: {existing}")
    
        # for user in users:
        #     ps.run(f"Add-MailboxPermission -Identity {mailbox} -User {user} -AccessRights FullAccess -InheritanceType All")
        #     ps.run(f"Add-RecipientPermission -Identity {mailbox} -Trustee {user} -AccessRights SendAs -Confirm:$false")
    
        # print("Done!")
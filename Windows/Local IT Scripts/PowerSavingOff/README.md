# PowerSavingOff

Skrypt wyłącza opcję **„Zezwalaj komputerowi na wyłączanie tego urządzenia w celu oszczędzania energii”** (Allow the computer to turn off this device to save power) dla urządzeń na laptopie. Ma ograniczyć utratę połączenia sieciowego przy pracy z monitorami/stacjami dokującymi USB-C (np. HP S5 524PU), gdy Windows usypia huby USB lub karty sieciowe.

Lokalizacja: `\\gdafile01\gdansk gcc\cops\Local IT Scripts\PowerSavingOff\`

## Pliki

| Plik | Opis |
|---|---|
| `PowerSavingOff.bat` | Launcher. Sprawdza uprawnienia administratora (w razie potrzeby prosi o podniesienie przez UAC) i uruchamia skrypt PowerShell. |
| `PowerSavingOff.ps1` | Właściwy skrypt. |
| `Logs\` | Logi z uruchomień (tworzony automatycznie). |
| `README.md` | Ten plik. |

## Jak uruchomić

Na laptopie użytkownika, w terminalu PowerShell **uruchomionym jako administrator**:

```powershell
& "\\gdafile01\gdansk gcc\cops\Local IT Scripts\PowerSavingOff\PowerSavingOff.bat"
```

Ścieżka musi być w jednych cudzysłowach, bo zawiera spacje.

Alternatywnie: dwuklik na `PowerSavingOff.bat` (pojawi się monit UAC). Skrypt działa na jednym urządzeniu naraz, uruchamiany ręcznie, gdy jest potrzebny.

### Przełączniki (opcjonalne)

| Przełącznik | Działanie |
|---|---|
| `-NoRestart` | Nie restartuje kart sieciowych. Połączenie zostaje, ale zmiana na kartach zacznie w pełni działać po restarcie laptopa lub karty. |
| `-KeepOpen` | Nie zamyka terminala, z którego uruchomiono skrypt. |

Przykład:

```powershell
& "\\gdafile01\gdansk gcc\cops\Local IT Scripts\PowerSavingOff\PowerSavingOff.bat" -NoRestart -KeepOpen
```

## Co robi skrypt

1. **Urządzenia widoczne przez WMI** (huby USB, kontrolery USB, HID, Bluetooth, urządzenia systemowe itd.): odznacza opcję oszczędzania energii wszędzie tam, gdzie jest zaznaczona. Zmiana działa od razu, bez restartu.
2. **Fizyczne karty sieciowe** (Wi-Fi, Ethernet PCIe, Ethernet USB, np. Realtek USB GbE): karty zwykle nie wystawiają tej opcji przez WMI, więc skrypt ustawia wartość `PnPCapabilities` w rejestrze (`HKLM\SYSTEM\CurrentControlSet\Control\Class\{4d36e972-e325-11ce-bfc1-08002be10318}\<numer>`) na wartość z ustawionymi bitami `24`. Zmienione karty są następnie **restartowane**.
3. **USB selective suspend** w aktywnym planie zasilania jest wyłączany (zasilanie sieciowe i bateria).
4. Log jest zapisywany lokalnie, a na końcu kopiowany na serwer. Po potwierdzeniu, że plik jest na serwerze, kopia lokalna jest usuwana.
5. Skrypt **zamyka terminal**, z którego został uruchomiony (po 10 sekundach odliczania), żeby nie został otwarty administracyjny PowerShell.

`-ExecutionPolicy Bypass` w pliku `.bat` dotyczy wyłącznie tego jednego procesu PowerShell. Nie zmienia ustawień systemu i nie jest zapamiętywane.

## Ważne: restart kart i zamykanie terminala

- Restart kart sieciowych oznacza **chwilowy brak sieci** (kilka do kilkunastu sekund). Sesja zdalna (np. TeamViewer) może się rozłączyć.
- Skrypt działa na laptopie i nie zależy od sesji zdalnej: po rozłączeniu dokończy pracę, skopiuje log (do 12 prób co 5 sekund) i zamknie terminal.
- Zamykany jest tylko proces powłoki administratora, z której wpisano polecenie. Sesja TeamViewera ani sesja użytkownika Windows nie są ruszane.
- W Windows Terminal powłoka zostanie zakończona, ale karta może pozostać z komunikatem o zakończonym procesie. Nie ma w niej aktywnej powłoki administratora.
- Przy uruchomieniu dwuklikiem nie ma terminala do zamknięcia; okno kończy się razem ze skryptem.

## Logi

- Nazwa: `NAZWAKOMPUTERA_rrrrMMdd_GGmmss.log`
- Lokalnie (tymczasowo): `C:\ProgramData\PowerSavingOff\Logs\`
- Na serwerze: `Logs\` obok skryptu (tworzony automatycznie).
- Log jest zapisywany lokalnie i kopiowany na serwer jednorazowo na końcu.
- Kopia lokalna jest **usuwana automatycznie, ale tylko gdy plik na serwerze został zweryfikowany** (istnieje i ma taki sam rozmiar jak lokalny).
- Jeśli kopiowanie na serwer się nie powiedzie, kopia lokalna **zostaje**, a skrypt wypisuje na żółto jej ścieżkę.

### Statusy w logu

| Status | Znaczenie |
|---|---|
| `Disabled` | Opcja była zaznaczona i została odznaczona. |
| `AlreadyOff` | Opcja była już odznaczona, bez zmian. |
| `FAILED` | Zmiana się nie powiodła (szczegóły w następnej linii). |
| `NoRegKey` | Nie znaleziono klucza rejestru karty sieciowej. |

Na końcu każdej sekcji jest linia `SUMMARY` z liczbami (zmienione / już wyłączone / błędy).

## Jak sprawdzić, że zadziałało

1. Otwórz log i sprawdź linie `SUMMARY` oraz statusy `FAILED`/`NoRegKey`.
2. Menedżer urządzeń, wybrane urządzenie, Właściwości, zakładka **Zarządzanie energią**: pole „Zezwalaj komputerowi na wyłączanie tego urządzenia...” powinno być odznaczone.
3. Dla kart sieciowych sprawdź po restarcie karty lub laptopa. W logu powinna być linia typu `Disabled Realtek USB GbE Family Controller (PnPCapabilities 0 -> 24)`.

## Ograniczenia

- Ustawienie dotyczy konkretnego urządzenia. Nowe urządzenie lub adapter USB wpięty w inny port USB-C Windows może potraktować jak nowy wpis z ustawieniami domyślnymi. Wtedy skrypt trzeba uruchomić ponownie.
- Aktualizacja sterownika lub ponowna instalacja urządzenia może przywrócić ustawienie domyślne.
- Wartość `PnPCapabilities = 24` to powszechnie opisywany wzorzec dla kart sieciowych, ale niektóre sterowniki mogą ją ignorować. Skrypt nie był testowany na wszystkich modelach laptopów.
- Wyłączenie USB selective suspend dotyczy planu zasilania aktywnego w chwili uruchomienia i obejmuje także nowe urządzenia USB, ale nie zmienia domyślnych ustawień pojedynczych urządzeń.
- Jeśli problemy z siecią nie ustąpią, sprawdź dodatkowo wersję sterownika karty sieciowej i firmware stacji HP oraz ustawienia zaawansowane karty (np. „Green Ethernet”, „Energy Efficient Ethernet”).

## Wersja

1.0, 2026-11-05

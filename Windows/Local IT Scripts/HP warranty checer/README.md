# HP Warranty Checker — Quick Guide

Checks warranty status for HP laptops in bulk by reading serial numbers from a
CSV file, looking each one up on HP's support site, and writing the results
back into the same CSV — ready to review and import into Snipe-IT.

## Files you need (all in the same folder)

| File | Purpose |
|---|---|
| `Run-HPWarrantyCheck.ps1` | The script you actually run, from PowerShell |
| `hp_warranty_csv_filler.py` | Does the actual work (opened automatically by the .ps1) |
| `hp_warranty_template.csv` | Example of correctly formatted input/output — for reference only |
| your own CSV (any name) | The file with your laptops' serial numbers |

---

## One-time setup

1. **Install Python 3.9+** from https://python.org — during install, check
   **"Add python.exe to PATH."**
2. **Allow PowerShell to run scripts** (only needed once ever, per machine).
   Open PowerShell and run:
   ```powershell
   Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
   ```
3. That's it — the script installs its own remaining dependencies
   (Playwright + a Chromium browser) automatically the first time you run it.

---

## CSV format

**Filename doesn't matter** — call it whatever you like (`export.csv`,
`assets.csv`, etc.), you just point the script at it.

**Column headers do matter.** Required and optional columns:

| Column | Required? | Notes |
|---|---|---|
| `Serial` | **Required** | Must be spelled exactly `Serial` |
| `Model` | Recommended | Used to skip non-HP laptops automatically |
| `Asset Tag` | Recommended | Just used for readable progress in the terminal |
| `Warranty` | Filled by script | Leave blank for rows you want checked |
| `Warranty Expires` | Filled by script | Leave blank for rows you want checked. If already filled, that row is skipped (won't be re-checked) |
| `Warranty Start (verify)` | Filled by script | Added automatically if missing |
| `Lookup Notes` | Filled by script | Added automatically if missing — tells you what happened with each row |
| `Product Number` | Optional | Only needed if a serial can't be found on its own — see Troubleshooting below |
| `Purchase Cost`, `EOL Date`, `Category`, `Status`, `Location` | Optional | Passed through untouched, useful to keep for your Snipe-IT import |

See `hp_warranty_template.csv` for a working example of all of this filled in.

---

## Running it

1. Open PowerShell and go to your folder:
   ```powershell
   cd "C:\path\to\your\folder"
   ```
2. Run:
   ```powershell
   .\Run-HPWarrantyCheck.ps1 -InputCsv .\yourfile.csv
   ```
3. A visible Chrome window will open and start checking serials automatically.
   **Don't close it manually** — let it run.
4. Results save continuously to `yourfile_updated.csv` in the same folder
   (or set your own name with `-OutputCsv .\somename.csv`).

**You can lock your screen (Windows+L) while it runs** — it keeps working in
the background.

### Useful options

```powershell
# Re-check rows that already have Warranty Expires filled (normally skipped)
.\Run-HPWarrantyCheck.ps1 -InputCsv .\yourfile.csv -Force

# Choose your own output filename
.\Run-HPWarrantyCheck.ps1 -InputCsv .\yourfile.csv -OutputCsv .\results_batch2.csv
```

### Interrupted run?

Just re-run the same command. Rows already completed (Warranty Expires
filled) are skipped, so it picks up roughly where it left off.

---

## After it finishes: always check "Lookup Notes"

This column tells you exactly what happened per row:

| Note | Meaning | What to do |
|---|---|---|
| `OK \| Status: Active/Expired` | Success | Nothing — data is good |
| `Skipped (model matches a different brand)` | Non-HP laptop | Nothing — expected |
| `Already had Warranty Expires — skipped` | Row wasn't touched | Nothing — pre-existing data kept |
| `Needs Product Number to disambiguate...` | HP needs a second ID | Add the Product Number (see below) and re-run |
| `Timeout...` / mentions CAPTCHA / "blocked" | HP is rate-limiting the automation | Wait a while (hours, not minutes) and re-run just those rows |

### If a serial needs a Product Number

Some serials won't resolve from the serial alone. If you see this in the
notes:
1. Go to https://support.hp.com/pl-pl/check-warranty manually, search the
   serial, and note the **Numer produktu** (Product Number) it asks for.
2. Add a `Product Number` column to your CSV (if not already there) and fill
   it in for that row.
3. Re-run the script — it'll pick that row up and use the product number
   automatically.

---

## Importing into Snipe-IT

- Map `Warranty Start (verify)` → **Purchase Date**
- Map `Warranty` → **Warranty**
- Leave **Warranty Expires** and **EOL Date** as *"Do Not Import"* — Snipe-IT
  calculates both of these on its own (Warranty Expires from Purchase Date +
  Warranty; EOL Date from the model's depreciation setting).
- Test on 2–3 rows first before importing the full file, and double-check
  "Update Existing Values" won't blank out fields (like Purchase Cost) that
  your CSV happens to leave empty for some rows.

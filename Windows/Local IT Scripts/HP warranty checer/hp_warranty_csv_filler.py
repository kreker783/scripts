"""
HP Warranty CSV Filler
=======================
HP-only. Reads an asset export CSV (Snipe-IT format) with columns:
  Asset Name, Asset Tag, Serial, Model, Category, Status,
  Location, Purchase Cost, Warranty, Warranty Expires, EOL Date

Optional column:
  Product Number  -> only needed for serials where HP's site asks for
                      it to disambiguate (you'll see "Needs Product
                      Number" in Lookup Notes if a row hits this).

For every row with a Serial number, looks up warranty info on HP's
support site and fills in:
  - Warranty          -> warranty length in months (e.g. "48 months")
  - Warranty Expires  -> warranty end date (DD.MM.YYYY)

All original columns are preserved. Two extra columns are appended so
you can verify/audit results before importing back into Snipe-IT:
  - Warranty Start (verify)
  - Lookup Notes

Rows that already have a value in "Warranty Expires" are skipped by
default (won't be re-checked/overwritten) unless --force is passed.

Everything is written to ONE output CSV, saved after every row, so an
interrupted run keeps whatever it already finished.

USAGE (usually called via the PowerShell wrapper, but can run directly):
  python hp_warranty_csv_filler.py --input assets.csv --output assets_updated.csv
  python hp_warranty_csv_filler.py --input assets.csv --output assets_updated.csv --force
"""

import argparse
import csv
import random
import re
import time
from datetime import datetime
from pathlib import Path

HP_LOCALE = "in-en"          # change to "us-en", "gb-en", etc. if needed
MIN_DELAY, MAX_DELAY = 12, 20  # seconds between HP lookups (slower = less likely to get blocked)
COOLDOWN_AFTER_FAILURES = 3     # consecutive failures before a longer pause
COOLDOWN_SECONDS = 90

# Model names containing any of these are treated as NOT HP and skipped.
# Everything else is attempted -- HP's own site will reject invalid serials
# gracefully, so it's safer to under-filter than over-filter.
OTHER_BRAND_KEYWORDS = [
    "dell", "latitude", "inspiron", "xps",
    "macbook", "apple", "imac",
    "asus", "acer", "msi", "toshiba", "samsung",
    "surface", "microsoft surface",
    "huawei", "vaio", "sony",
]

DATE_PAT = r"([A-Za-z]+ \d{1,2},? \d{4}|\d{1,2}/\d{1,2}/\d{4}|\d{4}-\d{2}-\d{2})"

_MONTHS = {m: i for i, m in enumerate(
    ["january", "february", "march", "april", "may", "june",
     "july", "august", "september", "october", "november", "december"], start=1)}

EXTRA_COLS = ["Warranty Start (verify)", "Lookup Notes"]


def normalize_date(raw: str):
    raw = raw.strip()
    m = re.match(r"(\d{1,2})/(\d{1,2})/(\d{4})", raw)
    if m:
        return f"{m.group(3)}-{int(m.group(1)):02d}-{int(m.group(2)):02d}"
    m = re.match(r"([A-Za-z]+)\s+(\d{1,2}),?\s+(\d{4})", raw)
    if m:
        mo = _MONTHS.get(m.group(1).lower())
        if mo:
            return f"{m.group(3)}-{mo:02d}-{int(m.group(2)):02d}"
    if re.match(r"\d{4}-\d{2}-\d{2}", raw):
        return raw
    return None


def to_display_date(iso_date: str) -> str:
    """Convert YYYY-MM-DD -> DD.MM.YYYY (Snipe-IT display style). Passes through if already unparsable."""
    if not iso_date:
        return ""
    try:
        d = datetime.strptime(iso_date, "%Y-%m-%d")
        return d.strftime("%d.%m.%Y")
    except Exception:
        return iso_date


def months_between(start: str, end: str):
    try:
        s = datetime.strptime(start, "%Y-%m-%d")
        e = datetime.strptime(end, "%Y-%m-%d")
        return str(round((e - s).days / 30.44))
    except Exception:
        return ""


def hp_check(page, serial: str, product_number: str = "") -> dict:
    result = {"start_date": "", "end_date": "", "months": "", "status": "", "notes": ""}
    try:
        url = f"https://support.hp.com/{HP_LOCALE}/checkwarranty"
        page.goto(url, timeout=30000, wait_until="domcontentloaded")

        try:
            page.click("#onetrust-accept-btn-handler", timeout=3000)
        except Exception:
            pass

        page.wait_for_selector("#inputtextpfinder", timeout=15000)
        page.fill("#inputtextpfinder", serial)
        page.click("#FindMyProduct", timeout=10000)

        # Try the normal redirect first, with a shorter timeout -- if HP needs
        # a Product Number to disambiguate this serial, it won't redirect and
        # will instead show a product-number prompt on the same page.
        reached_result = False
        try:
            page.wait_for_url("**/warrantyresult**", timeout=15000)
            reached_result = True
        except Exception:
            pass

        if not reached_result:
            body = page.inner_text("body")
            needs_product_number = re.search(r"product number", body, re.I) is not None

            if needs_product_number:
                if not product_number.strip():
                    result["notes"] = ("Needs Product Number to disambiguate this serial "
                                        "(none provided in CSV) -- check manually on HP's site")
                    return result

                # Fill product number and resubmit
                pn_filled = False
                for sel in ["input[placeholder*='Example']", "input[placeholder*='product']",
                            "input[name*='product']"]:
                    loc = page.locator(sel).first
                    if loc.count() > 0 and loc.is_visible():
                        loc.fill(product_number.strip())
                        pn_filled = True
                        break

                if not pn_filled:
                    result["notes"] = "Product Number field expected but not found on page"
                    return result

                submitted = False
                for sel in ["button:has-text('Submit')", "#FindMyProduct", "button:has-text('Find')"]:
                    try:
                        page.locator(sel).first.click(timeout=3000)
                        submitted = True
                        break
                    except Exception:
                        continue

                if not submitted:
                    result["notes"] = "Could not submit Product Number form"
                    return result

                page.wait_for_url("**/warrantyresult**", timeout=25000)
                reached_result = True
            else:
                # Not a product-number prompt -- re-raise as a normal timeout
                # so the generic diagnostic/backoff logic below handles it.
                raise TimeoutError("Did not reach warrantyresult page and no product-number prompt detected")

        try:
            page.wait_for_selector("text=Additional Information", timeout=15000)
        except Exception:
            page.wait_for_timeout(4000)

        body = page.inner_text("body")

        m = re.search(r"Start\s*[Dd]ate\s*\n\s*" + DATE_PAT, body)
        start = normalize_date(m.group(1)) if m else None
        m = re.search(r"End\s*[Dd]ate\s*\n\s*" + DATE_PAT, body)
        end = normalize_date(m.group(1)) if m else None
        m = re.search(r"\bStatus\s*\n\s*(Active|Expired|Out of [Ww]arranty)", body)
        status = m.group(1) if m else ""

        if not start and not end:
            result["notes"] = "No warranty data found (invalid serial, or HP page layout changed)"
            return result

        result["start_date"] = start or ""
        result["end_date"] = end or ""
        result["status"] = status
        if start and end:
            result["months"] = months_between(start, end)
        result["notes"] = "OK"

    except Exception as e:
        msg = str(e)
        if re.search(r"captcha|verify you are", msg, re.I):
            result["notes"] = "Blocked by CAPTCHA/bot check on HP site"
        else:
            # Timeouts usually mean HP never redirected to the results page --
            # capture what's actually on screen to tell block/CAPTCHA/layout-change apart.
            try:
                current_url = page.url
                snippet = page.inner_text("body")[:200].replace("\n", " ")
            except Exception:
                current_url = "(unavailable)"
                snippet = "(could not read page)"

            if re.search(r"captcha|robot|verify|unusual traffic|blocked", snippet, re.I):
                result["notes"] = f"Likely blocked/CAPTCHA. URL: {current_url} | Page text: {snippet}"
            else:
                result["notes"] = f"Timeout. URL: {current_url} | Page text: {snippet}"

    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True, help="Path to input CSV")
    parser.add_argument("--output", required=True, help="Path to write completed CSV")
    parser.add_argument("--force", action="store_true",
                         help="Re-check and overwrite rows that already have Warranty Expires filled")
    args = parser.parse_args()

    in_path = Path(args.input)
    if not in_path.exists():
        raise SystemExit(f"Input file not found: {in_path}")

    with open(in_path, newline="", encoding="utf-8-sig") as f:
        reader = csv.DictReader(f)
        original_fields = reader.fieldnames
        rows = list(reader)

    if "Serial" not in original_fields:
        raise SystemExit(f"Couldn't find a 'Serial' column. Found columns: {original_fields}")

    fieldnames = list(original_fields)
    for col in EXTRA_COLS:
        if col not in fieldnames:
            fieldnames.append(col)

    print(f"Loaded {len(rows)} rows from {in_path}")

    from playwright.sync_api import sync_playwright

    consecutive_failures = 0

    with sync_playwright() as pw:
        browser = pw.chromium.launch(headless=False)
        page = browser.new_page()

        for i, row in enumerate(rows, 1):
            serial = (row.get("Serial") or "").strip()
            model = (row.get("Model") or "").strip()
            tag = (row.get("Asset Tag") or "").strip()

            if not serial:
                row["Lookup Notes"] = "Skipped (no serial)"
                print(f"[{i}/{len(rows)}] {tag or '(no tag)'} — skipped, no serial")
                continue

            model_lower = model.lower()
            if any(kw in model_lower for kw in OTHER_BRAND_KEYWORDS):
                row["Lookup Notes"] = "Skipped (model matches a different brand)"
                print(f"[{i}/{len(rows)}] {tag} / {serial} — skipped, non-HP model '{model}'")
                continue

            already_done = (row.get("Warranty Expires") or "").strip()
            if already_done and not args.force:
                row.setdefault("Lookup Notes", "Already had Warranty Expires — skipped")
                print(f"[{i}/{len(rows)}] {tag} / {serial} — skipped, already filled")
            else:
                print(f"[{i}/{len(rows)}] {tag} / {serial} ...", end=" ", flush=True)
                product_number = (row.get("Product Number") or "").strip()
                wr = hp_check(page, serial, product_number)

                if wr["end_date"]:
                    row["Warranty Expires"] = to_display_date(wr["end_date"])
                if wr["months"]:
                    row["Warranty"] = f"{wr['months']} months"
                row["Warranty Start (verify)"] = to_display_date(wr["start_date"])
                row["Lookup Notes"] = wr["notes"] + (f" | Status: {wr['status']}" if wr["status"] else "")

                print(wr["notes"] if wr["notes"] != "OK" else f"OK — ends {wr['end_date']}")

                if wr["notes"] == "OK":
                    consecutive_failures = 0
                else:
                    consecutive_failures += 1

                if consecutive_failures >= COOLDOWN_AFTER_FAILURES:
                    print(f"    {consecutive_failures} failures in a row — HP may be rate-limiting. "
                          f"Cooling down for {COOLDOWN_SECONDS}s...")
                    time.sleep(COOLDOWN_SECONDS)
                    consecutive_failures = 0
                else:
                    time.sleep(random.uniform(MIN_DELAY, MAX_DELAY))

            # Save progress after every row so interruptions don't lose work
            with open(args.output, "w", newline="", encoding="utf-8") as out_f:
                writer = csv.DictWriter(out_f, fieldnames=fieldnames, extrasaction="ignore")
                writer.writeheader()
                writer.writerows(rows)

        browser.close()

    print(f"\nDone. Full results saved to {args.output}")
    print("Check the 'Lookup Notes' column for anything skipped, failed, or blocked.")


if __name__ == "__main__":
    main()

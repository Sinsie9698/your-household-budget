# Your Household Budget

A private budgeting app that runs on your own Windows computer. Your data never leaves it unless you turn on local hosting for other devices in your home.

## Install
Download **YourHouseholdBudget-Setup-x.y.z.exe** from the [latest release](https://github.com/Sinsie9698/your-household-budget/releases/latest) and run it. It installs for your Windows user (no administrator prompt) and puts an icon on the desktop. Windows may say it "protected your PC" because the installer isn't code-signed: click **More info → Run anyway**.

## Updates
When a newer release is published here, the app says **Update available** the first time it opens and keeps an **Update available** button next to the saved time. **Update now** downloads the new installer from this repo's Releases, installs it quietly and reopens the app. Budgets aren't touched.

## Publishing a new version (maintainer)
1. Change the files in `app\`.
2. Commit, then push a tag with the new version, for example `v1.1.0`.
3. GitHub Actions (`.github/workflows/release.yml`) builds the installer and publishes the release. Installed copies see it within a few hours, or the next time they're opened.

## Folders
- `app\` – everything that gets installed (the app page, the small local server, logos, icon, `version.txt`, `update.json` = which GitHub repo to check for updates)
- `installer\` – the Inno Setup script that turns `app\` into a setup .exe
- `.github\workflows\release.yml` – builds and publishes the installer for each version tag

## Try it without installing
Double-click `app\Your Household Budget.vbs`.

## Where data lives
`%APPDATA%\Your Household Budget`
- `budgets\` – one file per budget
- `backups\` – a dated copy of each budget once a day (last 60 kept)
- `logos\` – merchant logos downloaded on first use
- `config.json` – local hosting on/off and its PIN
- `server.log` – start/stop and error notes

Updating the app (installing a newer setup) never touches this folder.

## Using it
- **First run:** Run Setup asks for a budget name, who gets paid and how often, accounts (with optional goals), starting balances, which starter categories to keep, then your first CSV import.
- **Top-right:** "Signed on as …" menu (switch budgets, create a new budget, Run Setup), the network button for local hosting, and the settings cog.
- **Local hosting:** the network button shares the budget with phones and computers on the same Wi-Fi. The first time, it asks for a PIN that other devices must enter, and Windows asks once to allow network sharing. Click it again to stop. Windows must treat the network as Private.
- **Saving:** automatic. Changes save every minute and when the window closes; the top bar shows when it last saved.
- **Undo:** Ctrl+Z undoes the last change, Ctrl+Y redoes it.
- **Sandbox:** every install gets a "Sandbox" budget (marked Made-up data in the budget menu): a year of invented transactions for a typical two-income family, to explore the app without real data. **Reset Sandbox** in the banner at the top of Settings rebuilds it up to today.
- **Moving or backing up a budget:** Settings → Data file → **Export Your Household Budget** saves the open budget as a `.yhb` file. On another computer, choose **Import a .yhb file** on the first setup screen, or **Import a budget file** in Settings (it's added as a new budget).
- **Adding a logo:** hover any letter badge without a picture and click it to upload a picture or paste an image link. The logo is saved inside the budget, so it travels with exports.
- **Merchant logos:** about 240 common stores and billers are matched to their websites out of the box. Any other merchant is looked up once (official site via DuckDuckGo, icon via Google); if no official site is found it keeps its letter badge. Results are remembered in `logo-lookups.json` and icons in `logos\` in the data folder.
- **Towns Frequented** (Settings → Household): pick from the list of US towns. Those names are trimmed off the end of store names in statements, so small local businesses are recognized however the bank writes them: tidy names, the category you've used for that store before (when no rule matches), and a better logo search.
- **Targets:** click a category's Target in Budget to set your monthly goal. Insights suggests targets you can apply with one click.
- **Rules** apply to uncategorized transactions as soon as you save them.
- **Getting started** checklist on the Dashboard (import, categorize, targets, balances) until each step is done; it can be hidden.
- **Review uncategorized:** one transaction at a time with a suggested category and an optional "always do this" rule (Dashboard, Needs attention, or the Ledger button).
- **Targets** card on the Dashboard: spending vs. each monthly target for the selected month (green on track, yellow close, red over).
- **Password-protected exports:** add an optional password when exporting a .yhb file (AES-256, can't be opened without it; a forgotten password can't be recovered).
- **Recurring bills & subscriptions** (Insights): repeating charges from weekly to yearly, what's still to come this month, and flags for new, price-changed or missed charges.
- **Year-end summary** (Insights): totals for tax-related categories (donations, medical, childcare…) for any year, with a CSV of every transaction behind them.
- **Phone layout:** opened on a phone (through local hosting), the Dashboard shows the month's tiles, account balances and targets first.
- **New look** (Settings → Try the new look): a redesigned style with a side menu, a Dashboard band showing where the month's money went, and a phone list view of the Ledger. New installs start in it; people updating from an older version are offered it once. It starts in dark mode; pick any theme in Settings → Profile. The classic look stays available and keeps its own theme. The choice of look is remembered on each computer. Fonts: Gabarito and Figtree (SIL Open Font License).
- **Other tabs in the new look**: the Dashboard lists what needs doing as buttons; Budget has a View options button and tucks unused categories away; the Ledger is grouped by day; Net Worth opens with a chart and what you own and owe; Import shows which months each account has and which are missing; Settings is split into tabs.
- **Insights in the new look** has five tabs: Highlights (this month against your usual pace, plus findings as figures and small charts), Bills, Places, Save more, and Year (with the tax summary).
- **Restore a backup** (Settings → Data file): pick one of the last 60 daily copies; the current version is kept first so a restore can be undone.
- **Goals**: save for several things out of the accounts you already track. Give a goal an amount and a finish month (or an amount each month), then set aside every goal's share for the month with one button. A goal can also be a whole account, such as an emergency fund of 6 months of spending. Goals are compared with what's left over in the Forecast, and their money leaves projected savings in the month they're due. Nothing moves at your bank.
- **Forecast length**: drag Years ahead on the Forecast tab (1 to 40 years) and set Raises per year (3% in new budgets) and Savings interest beside it. Past one year the table goes year by year; click a year for its months. The mortgage stops at its estimated payoff, taxes and insurance continue.
- **Forecast assumptions** (inflation, pace vs targets, bonus pay) are in Settings.
- **Bank files recognized automatically:** Chase, Apple Card, American Express, Discover, Citi, Capital One. Others work too; you pick the columns once and they're remembered.

## Credits
Merchant website lookups: DuckDuckGo Instant Answer API.
Town list: GeoNames (geonames.org), licensed CC BY 4.0, via the all-the-cities package.

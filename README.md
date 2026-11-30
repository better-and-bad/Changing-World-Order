# Changing World Order

Where is every country in Ray Dalio's six-stage cycle of internal order? This repo scores about 180 countries from 1946 to 2024 on debt, inequality, growth, polarization, political and state violence, bureaucracy and rule of law, then assigns each country-year a stage.

Built by [better&bad](https://betterandbad.com).

![Stages of the World, 2024](stages_2024.png)

## The six stages

From Dalio's *Principles for Dealing with the Changing World Order*:

| Stage | Description |
|---|---|
| 1 | New order begins; new leadership consolidates power |
| 2 | Leadership builds the institutions and bureaucracy |
| 3 | Peace and prosperity |
| 4 | Excess: rising debt, widening wealth gaps, slowing growth |
| 5 | Bad financial conditions plus intense political conflict |
| 6 | Civil war or revolution |

Dalio describes these stages in words, not numbers, and has not published country-by-country assignments. Turning them into rules takes judgment calls. Every one of them is an argument of `score_card()` in `changing_world_order.R`, so you can change it and re-run.

## Method

**Two reference frames, chosen per indicator:**

- **Finance on absolute scales.** Debt is measured in % of GDP; debt and inequality trends as 10-year changes in percentage points; growth as 10-year annualized GDP per capita growth. If the whole world's debt rises, the model sees it.
- **Conflict and institutions against each country's own past.** Polarization, political violence, state violence, bureaucracy and rule of law are ranked against the same country's previous 30 years (0–1). People judge disorder against what they're used to, which is the "relative deprivation" logic. The ranking only uses past years, so there is no look-ahead. Moves smaller than a tolerance band count as ties, so a flat series doesn't turn noise into signal. Short histories are shrunk toward 0.5, and no rank is given until a country has 10 past years.

**Signals:**

| Signal | Rule (default) |
|---|---|
| `bad_finances` | Debt above 90% of GDP, **or** GDP per capita shrank over the past decade |
| `excess` | Debt up more than 15 pp in 10 years, **or** top-10% income share up more than 2 pp |
| `n_conflict` | How many of the 5 conflict/institution ranks are above 0.65 (elevated for that country) |

**Stage rules**, checked in order; the first match wins:

| Rule | Stage |
|---|---|
| No V-Dem data | unclassified |
| Civil war (UCDP, 1,000+ battle deaths that year) | 6 |
| New order began 0–4 years ago | 1 |
| New order began 5–9 years ago | 2 |
| 3+ conflict signals elevated | 5 |
| Bad finances **and** 2+ conflict signals | 5 |
| Bad finances, excess, **or** 2 conflict signals | 4 |
| Anything else | 3 |

"New order" dates are hand-coded for 10 major economies in the `order_start` table, each with its reason: a change in who rules that happened outside the normal process (coup, revolution, civil-war victory, independence, or a constitutional re-founding during a crisis). Other countries skip stages 1–2.

## Does it predict anything?

`validate()` checks whether each stage comes before a civil war starting within five years, compared with stage 3. `output/validation.csv` has the onset rate and lift by stage. `output/sensitivity.csv` shows what share of country-years change stage when each threshold moves. Read both before quoting a stage as a forecast.

## Data sources

All raw data is in the repo root.

| Indicator | Source | Series | File |
|---|---|---|---|
| Government debt, % GDP | IMF | Historical Public Debt (`d`), filled with WEO (`GGXWDG_NGDP`) | `debt_d.csv`, `debt_weo.csv` |
| Top 10% pre-tax income share | World Inequality Database | `sptinc992j`, p90p100 | `gap.csv` |
| Polarization | V-Dem | `v2cacamps` | `vdem_long.csv` |
| Political violence (non-state actors) | V-Dem | `v2caviol` | `vdem_long.csv` |
| State political killings | V-Dem | `v2clkill` (inverted) | `vdem_long.csv` |
| Impartial public administration | V-Dem | `v2clrspct` (inverted) | `vdem_long.csv` |
| Rule of law | V-Dem | `v2x_rule` (1 − index) | `vdem_long.csv` |
| GDP per capita (10-yr growth) | Maddison Project 2023; World Bank WDI for 2023+ | `gdppc`; `NY.GDP.PCAP.KD` | `mpd.csv`; downloaded |
| Civil war | UCDP/PRIO Armed Conflict Dataset | intrastate wars, intensity 2 | `civil_war.csv` |

The V-Dem series in `vdem_long.csv` are already signed so that higher = more disorder.

## How to run

Requires R 4.1+ (native `|>` pipe and `\(x)` lambdas).

```r
install.packages(c("tidyverse", "countrycode", "slider", "forcats", "maps"))
# optional: "WDI" (2023–24 growth), "showtext" (Nunito font), "gganimate" + "av" (animation)

setwd("path/to/Changing-World-Order")   # or open the folder as an RStudio project
source("changing_world_order.R")
```

To render the 1950–2024 animated map, set `ANIMATE <- TRUE` at the top of the script.

## Outputs

| File | What it is |
|---|---|
| `output/stages.csv` | One row per country-year: indicators, own-history ranks, signals, stage |
| `output/validation.csv` | Civil-war onset rate within 5 years, by stage, and lift vs stage 3 |
| `output/sensitivity.csv` | Share of country-years that change stage when each threshold moves |
| `output/stages_1960.png`, `output/stages_2024.png` | World maps of stages |
| `output/stages_1950_2024.mp4` | Animated map (only when `ANIMATE <- TRUE`) |

## Caveats

- **This is an estimate, not Dalio's own classification.** The thresholds are better&bad's.
- **Own-history ranks measure change, not level.** A country with chronic violence can look "normal for itself," and a stable democracy can look stressed after a modest rise. Read the raw values in `stages.csv` alongside the ranks.
- **Early years are thin.** V-Dem data here starts in 1946, so ranks begin around 1956. WID inequality and IMF debt are sparse for many countries before 1980, so early stages lean on the governance and violence indicators.
- **Debt splice.** Debt combines two IMF series. A jump where one hands off to the other can be a definition break, not a real change.
- **Civil-war coding.** UCDP counts some transnational conflicts as intrastate. Conflict 418 (United States vs al-Qaida) is excluded; add others to `exclude_conflicts` after checking the raw rows. Historical states without an ISO code (e.g. South Vietnam) drop out.
- **Inequality data.** About 1 in 8 ten-year changes in WID's top-10% share are exactly zero, which likely reflects imputed values carried forward. Malawi's sharp fall around 2004–07 looks like a series break.
- **Order age is hand-coded for 10 countries.** Everyone else skips stages 1–2.

## Repo structure

```
├── changing_world_order.R   the whole pipeline: data → ranks → stages → checks → maps
├── debt_d.csv, debt_weo.csv, gap.csv, vdem_long.csv, mpd.csv, civil_war.csv
└── output/                  generated by the script
```

## License

Code is MIT licensed. The underlying data belongs to its publishers; check each source's terms before redistributing it. If you use the charts, credit better&bad.

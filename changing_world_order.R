# =============================================================================
# Changing World Order: where is every country in Dalio's internal-order cycle?
# better&bad (betterandbad.com)
#
# Run from the repo root (open the folder as an RStudio project, or setwd() to it).
# Reads the CSVs in this repo; only the 2023–24 growth fill downloads anything
# (World Bank WDI), and the script runs without it.
#
# Method in one paragraph:
#   Finance is measured on absolute scales (debt % of GDP, 10-yr changes in
#   percentage points, 10-yr growth). Conflict and institutions are measured
#   against each country's OWN past 30 years (a rolling, look-ahead-free
#   percentile), because people judge disorder against what they're used to.
#   A rule cascade then assigns each country-year one of Dalio's six stages.
#   Every threshold is an argument of score_card(), so you can change and re-run.
# =============================================================================

library(tidyverse)
library(countrycode)
library(slider)
library(forcats)

ANIMATE <- FALSE          # TRUE = also render the 1950–2024 map animation (needs gganimate + av)
yrs     <- 1946:2024      # UCDP conflict data starts in 1946
dir.create("output", showWarnings = FALSE)


# ---- 0. Brand ------------------------------------------------------------------
bb_colors <- list(bg = "#f5f0e8", text = "#1a1a1a", subtext = "#666666", grid = "#e8e0d0",
                  book = "#6366f1", world = "#10b981", policy = "#f97316")

stage_labs <- c("1" = "1 New order", "2" = "2 Building", "3" = "3 Peace & prosperity",
                "4" = "4 Excess", "5" = "5 Bad finances + conflict", "6" = "6 Civil war",
                "No data" = "No data")
stage_cols <- c("1" = "#b3dfc8", "2" = "#7fcaa6", "3" = "#4fb382",
                "4" = "#f0c4a0", "5" = "#eca06a", "6" = "#e87a35",
                "No data" = "#d9d9d9")

base_font <- "sans"
if (requireNamespace("showtext", quietly = TRUE)) {
  try({
    sysfonts::font_add_google("Nunito", "Nunito")
    showtext::showtext_auto()
    base_font <- "Nunito"
  }, silent = TRUE)
}

theme_bb_map <- function(base_size = 12) {
  theme_void(base_size = base_size, base_family = base_font) +
    theme(plot.background  = element_rect(fill = bb_colors$bg, color = NA),
          panel.background = element_rect(fill = bb_colors$bg, color = NA),
          text          = element_text(color = bb_colors$text),
          plot.title    = element_text(size = base_size * 2, face = "bold", margin = margin(b = 6)),
          plot.subtitle = element_text(color = bb_colors$subtext, margin = margin(b = 12)),
          plot.caption  = element_text(color = bb_colors$subtext, hjust = 0, size = base_size * 0.75),
          plot.title.position = "plot",
          legend.position = "top",
          legend.margin   = margin(t = 4, b = 10),
          plot.margin     = margin(16, 20, 12, 20))
}

map_caption <- paste("Source: IMF, WID, V-Dem, UCDP/PRIO, Maddison Project, World Bank",
                     "\nbetter&bad methodology, adapted from Ray Dalio's Principles for Dealing with the Changing World Order")


# ---- 1. Helpers ------------------------------------------------------------------

# Annualized 10-yr growth of GDP per capita (%). match() is gap-safe; lag(x, 10) is not.
g10 <- function(data) {
  data |>
    group_by(iso3) |>
    arrange(year, .by_group = TRUE) |>
    mutate(g10 = ((gdppc / gdppc[match(year - 10, year)])^(1 / 10) - 1) * 100) |>
    ungroup() |>
    select(iso3, year, g10)
}

# 10-yr change in percentage points (both inputs are already in %)
chg <- function(data) {
  data |>
    group_by(iso3, indicator) |>
    arrange(year, .by_group = TRUE) |>
    mutate(value = value - value[match(year - 10, year)]) |>
    ungroup() |>
    mutate(indicator = paste0(indicator, "_change"))
}

# Where does this year sit in the country's own previous `window` years? (0–1, no look-ahead)
#   tol   : moves smaller than this count as ties (stops a flat series amplifying noise)
#   min_n : no rank until there are this many past years
#   k     : shrinks short histories toward 0.5; caps the max at (n + k/2)/(n + k), ~0.875
own_rank <- function(x, year, window = 30, min_n = 10, k = 10, tol = 0) {
  slide_index_dbl(x, year, \(w) {
    cur  <- w[length(w)]
    past <- w[-length(w)]; past <- past[!is.na(past)]
    n <- length(past)
    if (is.na(cur) || n < min_n) return(NA_real_)
    r <- mean(past < cur - tol) + 0.5 * mean(abs(past - cur) <= tol)
    (n * r + k * 0.5) / (n + k)
  }, .before = window)
}


# ---- 2. Order age: hand-coded regime breaks (10 major economies) ------------------
# A new order = the rules for choosing who rules changed outside the normal process
# (coup, revolution, civil-war victory, independence, crisis re-founding).
order_start <- tribble(
  ~iso3, ~country,         ~order_start, ~basis,
  "USA", "United States",  1865, "End of the Civil War",
  "GBR", "United Kingdom", 1688, "Glorious Revolution; last constitutional re-founding",
  "FRA", "France",         1946, "Fourth Republic constitution",
  "FRA", "France",         1958, "Fifth Republic constitution",
  "DEU", "Germany",        1949, "Federal Republic founded (1990 reunification kept the constitution)",
  "JPN", "Japan",          1947, "Postwar constitution takes effect",
  "CHN", "China",          1949, "People's Republic founded",
  "IND", "India",          1947, "Independence (constitution 1950)",
  "BRA", "Brazil",         1946, "New constitution after the end of Vargas's Estado Novo",
  "BRA", "Brazil",         1964, "Military coup",
  "BRA", "Brazil",         1985, "Return to civilian rule",
  "ARG", "Argentina",      1955, "Revolución Libertadora ousts Perón",
  "ARG", "Argentina",      1966, "Military coup (Onganía)",
  "ARG", "Argentina",      1976, "Military coup (junta)",
  "ARG", "Argentina",      1983, "Return to democracy",
  "RUS", "Russia",         1917, "Bolshevik Revolution (USSR)",
  "RUS", "Russia",         1991, "Dissolution of the Soviet Union"
)


# ---- 3. Data ------------------------------------------------------------------------

# Debt, % GDP: IMF Historical Public Debt ("d"), WEO (GGXWDG_NGDP) fills recent years
debt_d   <- read_csv("debt_d.csv",   show_col_types = FALSE)
debt_weo <- read_csv("debt_weo.csv", show_col_types = FALSE)

debt <- full_join(debt_d   |> transmute(iso3, year = as.integer(year), debt_d   = value),
                  debt_weo |> transmute(iso3, year = as.integer(year), debt_weo = value),
                  by = c("iso3", "year")) |>
  transmute(iso3, year, value = coalesce(debt_d, debt_weo), indicator = "debt_gdp")

# Inequality: WID top-10% pre-tax income share, % (already tidy)
gap <- read_csv("gap.csv", show_col_types = FALSE) |>
  mutate(year = as.integer(year))

# Governance and violence: V-Dem, already signed so higher = more disorder
#   polarization (v2cacamps), political_violence (v2caviol, non-state actors),
#   state_violence (-v2clkill), broken_bureaucracy (-v2clrspct), weak_rule_of_law (1 - v2x_rule)
vdem_long <- read_csv("vdem_long.csv", show_col_types = FALSE) |>
  mutate(year = as.integer(year))

# Civil war: UCDP/PRIO intrastate wars (1,000+ battle deaths in the year)
# Conflict 418 is "United States vs al-Qaida": UCDP codes it intrastate, but it is
# transnational terrorism, not a civil war. Add other IDs here after checking raw rows.
exclude_conflicts <- c(418)

civil_war <- read_csv("civil_war.csv", show_col_types = FALSE,
                      col_types = cols(.default = col_character())) |>
  mutate(across(c(year, type_of_conflict, intensity_level, conflict_id), as.integer)) |>
  filter(type_of_conflict %in% c(3, 4),   # 3 = intrastate, 4 = internationalized intrastate
         intensity_level == 2,            # 2 = war
         !conflict_id %in% exclude_conflicts) |>
  separate_longer_delim(gwno_loc, delim = ", ") |>
  mutate(iso3 = countrycode(as.numeric(gwno_loc), "gwn", "iso3c", warn = FALSE,
                            custom_match = c("345" = "SRB", "678" = "YEM",
                                             "680" = "YEM", "751" = "IND"))) |>
  filter(!is.na(iso3)) |>                 # historical states without an ISO code drop here
  distinct(iso3, year) |>
  mutate(civil_war = TRUE)

# Growth: Maddison Project (to 2022); World Bank WDI fills 2023+ if it can be downloaded
mpd <- read_csv("mpd.csv", show_col_types = FALSE)

g_mpd <- mpd |>
  filter(!is.na(gdppc)) |>
  transmute(iso3 = countrycode, year = as.integer(year), gdppc) |>
  g10()

g_wdi <- tryCatch({
  WDI::WDI(country = "all", indicator = c(gdppc = "NY.GDP.PCAP.KD"),
           start = 1960, end = max(yrs), extra = TRUE) |>
    filter(!is.na(gdppc), region != "Aggregates", !is.na(iso3c)) |>
    transmute(iso3 = iso3c, year = as.integer(year), gdppc) |>
    g10()
}, error = function(e) {
  message("WDI download skipped (", conditionMessage(e), "); growth ends in 2022.")
  tibble(iso3 = character(), year = integer(), g10 = double())
})

growth <- full_join(g_mpd, g_wdi, by = c("iso3", "year"), suffix = c("_mpd", "_wdi")) |>
  transmute(iso3, year,
            value = -coalesce(g10_mpd, g10_wdi),   # negated: higher = slower growth; > 0 = shrinking
            indicator = "slow_growth")


# ---- 4. Panel ------------------------------------------------------------------------
levels_panel <- bind_rows(debt, gap, vdem_long, growth)

trend <- levels_panel |>
  filter(indicator %in% c("debt_gdp", "top10_share")) |>
  chg()

panel <- bind_rows(levels_panel, trend) |>
  filter(year %in% yrs, !is.na(value)) |>
  mutate(geo = countrycode(iso3, "iso3c", "country.name", warn = FALSE)) |>
  filter(!is.na(geo))

panel_wide <- panel |>
  pivot_wider(id_cols = c(iso3, year, geo), names_from = indicator, values_from = value) |>
  left_join(civil_war, by = c("iso3", "year")) |>
  left_join(select(order_start, iso3, order_start),
            by = join_by(iso3, closest(year >= order_start))) |>
  mutate(civil_war = coalesce(civil_war, FALSE),
         duration  = year - order_start)

# Conflict and institutions, ranked against the country's own past 30 years
panel_wide <- panel_wide |>
  group_by(iso3) |>
  arrange(year, .by_group = TRUE) |>
  mutate(
    political_violence_rel = own_rank(political_violence, year, tol = 0.25),
    state_violence_rel     = own_rank(state_violence,     year, tol = 0.25),
    broken_bureaucracy_rel = own_rank(broken_bureaucracy, year, tol = 0.25),
    weak_rule_of_law_rel   = own_rank(weak_rule_of_law,   year, tol = 0.03),
    polarization_rel       = own_rank(polarization,       year, tol = 0.25)
  ) |>
  ungroup()


# ---- 5. Score card ---------------------------------------------------------------------
conflict_vars <- c("political_violence_rel", "state_violence_rel", "broken_bureaucracy_rel",
                   "weak_rule_of_law_rel", "polarization_rel")

score_card <- function(data,
                       bad_debt   = 90,    # debt/GDP %: finances under strain
                       debt_up    = 15,    # pp rise in debt over 10 yrs: excess building
                       inequal_up = 2,     # pp rise in top-10% share over 10 yrs: excess building
                       conflict   = 0.65,  # own-history rank that counts as "elevated"
                       broad      = 3) {   # elevated signals (of 5) that = broad conflict
  data |>
    mutate(
      bad_finances = coalesce(debt_gdp > bad_debt, FALSE) | coalesce(slow_growth > 0, FALSE),
      excess       = coalesce(debt_gdp_change > debt_up, FALSE) |
        coalesce(top10_share_change > inequal_up, FALSE),
      n_data       = rowSums(!is.na(across(all_of(conflict_vars)))),
      n_conflict   = rowSums(across(all_of(conflict_vars)) > conflict, na.rm = TRUE),
      stage = case_when(                                                  # first match wins
        n_data == 0                             ~ NA_integer_,            # no V-Dem data
        civil_war                               ~ 6L,                     # war
        between(duration, 0, 4)                 ~ 1L,                     # new order
        between(duration, 5, 9)                 ~ 2L,                     # building
        n_conflict >= broad                     ~ 5L,                     # broad conflict
        bad_finances & n_conflict >= 2          ~ 5L,                     # strain + conflict
        bad_finances | excess | n_conflict >= 2 ~ 4L,                     # something building
        .default                                = 3L                      # nothing elevated
      )
    )
}

panel_score <- score_card(panel_wide)
write_csv(panel_score, "output/stages.csv")


# ---- 6. Checks ---------------------------------------------------------------------------

# Stage mix in a few benchmark years
panel_score |>
  filter(year %in% c(1960, 1990, 2024), !is.na(stage)) |>
  count(year, stage) |>
  group_by(year) |> mutate(share = round(n / sum(n), 2)) |> ungroup() |>
  print(n = Inf)

# Spot-check the US
panel_score |>
  filter(iso3 == "USA", year %in% c(1960, 2001, 2024)) |>
  select(year, debt_gdp, slow_growth, debt_gdp_change, top10_share_change,
         all_of(conflict_vars), bad_finances, excess, n_conflict, stage) |>
  print(width = Inf)

# Validation: does a stage predict a civil war starting within the next 5 years?
validate <- function(stages, horizon = 5) {
  stages |>
    group_by(iso3) |>
    arrange(year, .by_group = TRUE) |>
    mutate(onset = civil_war & !lag(civil_war, 1, default = FALSE) & !lag(civil_war, 2, default = FALSE),
           onset_ahead = slide_lgl(lead(onset, default = FALSE), any, .after = horizon - 1)) |>
    ungroup() |>
    filter(!civil_war, year <= max(yrs) - horizon, !is.na(stage)) |>
    group_by(stage) |>
    summarise(n = n(), onset_rate = mean(onset_ahead), .groups = "drop") |>
    mutate(lift_vs_stage3 = onset_rate / onset_rate[stage == 3])
}

validation <- validate(panel_score)
print(validation)
write_csv(validation, "output/validation.csv")

# Sensitivity: share of country-years that change stage when one threshold moves
base_stage <- panel_score$stage
sensitivity <- tribble(
  ~param,       ~low,  ~high,
  "bad_debt",   80,    100,
  "debt_up",    10,    20,
  "inequal_up", 1.5,   2.5,
  "conflict",   0.60,  0.70
) |>
  mutate(changed_low  = map2_dbl(param, low,  \(p, v) mean(do.call(score_card, setNames(list(panel_wide, v), c("data", p)))$stage != base_stage, na.rm = TRUE)),
         changed_high = map2_dbl(param, high, \(p, v) mean(do.call(score_card, setNames(list(panel_wide, v), c("data", p)))$stage != base_stage, na.rm = TRUE)))
print(sensitivity)
write_csv(sensitivity, "output/sensitivity.csv")


# ---- 7. Maps -----------------------------------------------------------------------------
geo <- map_data("world") |>
  filter(region != "Antarctica") |>
  mutate(iso3 = countrycode(region, "country.name", "iso3c", warn = FALSE))

stage_scale <- scale_fill_manual(values = stage_cols, labels = stage_labs,
                                 breaks = names(stage_labs), drop = FALSE, name = NULL)
stage_guide <- guides(fill = guide_legend(nrow = 1, label.position = "bottom",
                                          keywidth = unit(1.4, "cm"), keyheight = unit(0.3, "cm")))

plot_year <- function(yr, title = paste0("Stages of the World, ", yr),
                      subtitle = "Internal order by country: debt, inequality, growth, conflict & rule of law") {
  geo |>
    left_join(panel_score |> filter(year == yr) |> select(iso3, stage), by = "iso3") |>
    mutate(stage = fct_na_value_to_level(factor(stage, levels = 1:6), "No data")) |>
    ggplot(aes(long, lat, group = group, fill = stage)) +
    geom_polygon(color = bb_colors$bg, linewidth = 0.1) +
    stage_scale + stage_guide +
    coord_fixed(1.3) +
    labs(title = title, subtitle = subtitle, caption = map_caption) +
    theme_bb_map() +
    theme(legend.text = element_text(size = 8))
}

for (yr in c(1960, 2024)) {
  ggsave(sprintf("output/stages_%d.png", yr), plot_year(yr),
         width = 9.6, height = 5.4, dpi = 200, bg = bb_colors$bg)
}


# ---- 8. Animation (optional) ----------------------------------------------------------------
if (ANIMATE) {
  library(gganimate)
  reel_years <- 1950:2024
  
  map_df <- cross_join(geo, tibble(year = reel_years)) |>       # every polygon x every year
    left_join(select(panel_score, iso3, year, stage), by = c("iso3", "year")) |>
    arrange(year, group, order) |>                               # keep polygon points in order
    mutate(stage = fct_na_value_to_level(factor(stage, levels = 1:6), "No data"))
  
  anim <- ggplot(map_df, aes(long, lat, group = group, fill = stage)) +
    geom_polygon(color = bb_colors$bg, linewidth = 0.1) +
    geom_text(data = tibble(year = reel_years), aes(x = -165, y = -45, label = year),
              inherit.aes = FALSE, hjust = 0, vjust = 0, family = base_font,
              fontface = "bold", size = 18, color = bb_colors$text) +
    stage_scale + stage_guide +
    coord_fixed(1.3) +
    labs(title = "It's a Late-Stage World", subtitle = "Internal order by country",
         caption = map_caption) +
    theme_bb_map() +
    theme(legend.text = element_text(size = 8)) +
    transition_manual(year)
  
  animate(anim, width = 1080, height = 1080, res = 100, fps = 5, bg = bb_colors$bg,
          renderer = av_renderer("output/stages_1950_2024.mp4"))
}
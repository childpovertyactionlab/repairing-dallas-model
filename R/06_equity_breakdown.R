# =============================================================================
# 06_equity_breakdown.R - Stage 6: City of Dallas repair-need breakdowns by
# tenure (the primary deliverable; replaces the former cost stage).
# Allocates the model's tract-level "homes needing repair" to owner- and
# renter-occupied units (by tract tenure share) and splits each by income band,
# householder age (seniors), race/ethnicity, and household composition
# (single-parent). Sums across all in-city tracts -> citywide totals.
#
# METHOD NOTE: spatial allocation. Counts are anchored to the AHS metro totals;
# within a tract, repair need is assumed proportional across subgroups
# (ecological assumption) - so shares are the most robust output.
#   Output: printed to console; also kept in memory as `equity_tbl` for stage 08.
# =============================================================================

if (!exists("CFG")) source("R/00_setup.R")   # run from project root

tf    <- loadrds("tract_features.rds")
homes <- loadrds("homes_needing_repair.rds")   # GEOID, homes_needing, units_adj

# --- ACS tenure tables (tract level) -----------------------------------------
vars <- c(
  occ_total="B25003_001", o_occ="B25003_002", r_occ="B25003_003",
  # race/ethnicity of householder (X_002 owner, X_003 renter)
  o_wnh="B25003H_002", o_black="B25003B_002", o_asian="B25003D_002", o_hisp="B25003I_002",
  r_wnh="B25003H_003", r_black="B25003B_003", r_asian="B25003D_003", r_hisp="B25003I_003",
  # householder age (B25007)
  o_age="B25007_002", o_a1="B25007_003", o_a2="B25007_004", o_a3="B25007_005", o_a4="B25007_006",
  o_a5="B25007_007", o_a6="B25007_008", o_a7="B25007_009", o_a8="B25007_010", o_a9="B25007_011",
  r_age="B25007_012", r_a1="B25007_013", r_a2="B25007_014", r_a3="B25007_015", r_a4="B25007_016",
  r_a5="B25007_017", r_a6="B25007_018", r_a7="B25007_019", r_a8="B25007_020", r_a9="B25007_021",
  # household income (B25118)
  o_inc="B25118_002", o_i1="B25118_003", o_i2="B25118_004", o_i3="B25118_005", o_i4="B25118_006",
  o_i5="B25118_007", o_i6="B25118_008", o_i7="B25118_009", o_i8="B25118_010", o_i9="B25118_011",
  o_i10="B25118_012", o_i11="B25118_013",
  r_inc="B25118_014", r_i1="B25118_015", r_i2="B25118_016", r_i3="B25118_017", r_i4="B25118_018",
  r_i5="B25118_019", r_i6="B25118_020", r_i7="B25118_021", r_i8="B25118_022", r_i9="B25118_023",
  r_i10="B25118_024", r_i11="B25118_025",
  # household type (B25115): single-parent = male + female no-spouse w/ own children
  o_hh="B25115_002", o_married="B25115_004", o_spm="B25115_009", o_spf="B25115_012",
  r_hh="B25115_015", r_married="B25115_017", r_spm="B25115_022", r_spf="B25115_025")

say_head("06", "Equity breakdown — tenure & demographics")
say_step("Pulling ACS tenure / income / age / race / household-type tables for MSA tracts")
acs <- acs_pull(vars, counties = CFG$msa_county_fips) |> mutate(across(-GEOID, scrub_census))

city <- tf |> filter(in_city) |> select(GEOID) |>
  left_join(homes |> select(GEOID, homes_needing), by = "GEOID") |>
  left_join(acs, by = "GEOID")
all_need <- sum(city$homes_needing, na.rm = TRUE)

# Allocate a tenure's repair need within each tract by subgroup share, sum city.
alloc <- function(df, need, denom, groups, tot) {
  purrr::imap_dfr(groups, function(numvars, label) {
    num <- rowSums(as.matrix(df[, numvars, drop = FALSE]), na.rm = TRUE)
    share <- ifelse(df[[denom]] > 0, num / df[[denom]], 0)
    tibble(category = label, units_need = sum(need * share, na.rm = TRUE))
  }) |> mutate(share_pct = round(100 * units_need / tot, 1), units_need = round(units_need))
}

# --- run per tenure ----------------------------------------------------------
build <- function(pfx, occ_var) {
  g <- function(s) paste0(pfx, s)                     # prefixed var name
  need <- city$homes_needing * ifelse(city$occ_total > 0, city[[occ_var]] / city$occ_total, 0)
  TOT  <- sum(need, na.rm = TRUE)
  income <- alloc(city, need, g("inc"), setNames(list(
    c(g("i1"),g("i2"),g("i3")), c(g("i4"),g("i5")), c(g("i6"),g("i7")), g("i8"),
    c(g("i9"),g("i10"),g("i11"))),
    c("Under $15k","$15k-$25k","$25k-$50k","$50k-$75k","$75k+")), TOT)
  age <- alloc(city, need, g("age"), setNames(list(
    c(g("a1"),g("a2")), c(g("a3"),g("a4")), c(g("a5"),g("a6")), c(g("a7"),g("a8"),g("a9"))),
    c("Under 35","35-54","55-64","65+ (seniors)")), TOT)
  race <- alloc(city, need, occ_var, setNames(list(g("wnh"), g("black"), g("hisp"), g("asian")),
    c("White (non-Hisp.)","Black","Hispanic","Asian")), TOT)
  race <- bind_rows(race, tibble(category="Other / Two+",
    units_need=round(max(0, TOT - sum(race$units_need))),
    share_pct=round(100*max(0, TOT - sum(race$units_need))/TOT,1)))
  hh <- alloc(city, need, g("hh"), setNames(list(c(g("spm"),g("spf")), g("married")),
    c("Single-parent (own children)","Married-couple family")), TOT)
  hh <- bind_rows(hh, tibble(category="Other households",
    units_need=round(max(0, TOT - sum(hh$units_need))),
    share_pct=round(100*max(0, TOT - sum(hh$units_need))/TOT,1)))

  tenure_lbl <- if (pfx == "o_") "Owner-occupied" else "Renter-occupied"
  bind_rows(
    tibble(dimension="TOTAL", category=paste0(tenure_lbl, " units needing repair"),
           units_need=round(TOT), share_pct=round(100*TOT/all_need,1)),
    mutate(income, dimension="By income band"),
    mutate(age,    dimension="By householder age"),
    mutate(race,   dimension="By race/ethnicity"),
    mutate(hh,     dimension="By household composition")) |>
    mutate(tenure = tenure_lbl) |>
    select(tenure, dimension, category, units_need, share_pct)
}

out_tbl <- bind_rows(build("o_", "o_occ"), build("r_", "r_occ"))
say_step("Allocating repair need to subgroups by tract composition, summing citywide")
say_kv("city homes needing repair", fmt_int(all_need))
for (t in unique(out_tbl$tenure)) {
  message("\n  ── ", t, " ", strrep("─", max(3L, CONSOLE_WIDTH - nchar(t) - 6)))
  print(as_tibble(out_tbl |> filter(tenure == t) |> select(dimension, category, units_need, share_pct)), n = 100)
}
saverds(out_tbl, "equity_tbl")
message("")
say_note("Counts anchored to 2023 AHS metro totals; within-tract splits are proportional (ecological), so shares are the most robust output.")
say_done("06")

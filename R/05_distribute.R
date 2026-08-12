# =============================================================================
# 05_distribute.R - Stage 2: distribute AHS MSA-wide repair counts to tracts
# by the PCA score (linear, totals preserved), then collapse to "homes needing
# repair" via External/Internal/MEP grouping with a 30% overlap assumption.
#
# Two-level per the report:
#   (a) distribute each repair type across ALL MSA tracts using score_msa;
#   (b) derive the city subtotal per type (in-city portion of MSA allocation);
#   (c) redistribute the city subtotal across in-city tracts using score_city.
# Outputs: in-memory `repairs_city.rds` (GEOID x repair_type x count, long)
#          and `homes_needing_repair.rds` (GEOID + ext/int/mep + homes)
# =============================================================================

if (!exists("CFG")) source("R/00_setup.R")   # run from project root

say_head("05", "Distributing repairs to tracts")
say_step("Loading scores, tract features, and AHS metro repair totals")
scores <- loadrds("scores.rds")
tf     <- loadrds("tract_features.rds")
ahs    <- readr::read_csv(P(CFG$ahs_repairs_csv), show_col_types = FALSE)
beta   <- if (is.null(CFG$distribution_beta)) 0.5 else CFG$distribution_beta

# Distribute a single total T across rows with `units` and `score`, preserving
# the total. Lower score -> more repairs (linear). Weights clamped >= 0.
distribute_total <- function(units, score, T) {
  keep <- units > 0 & is.finite(score)
  if (!any(keep) || T <= 0) return(rep(0, length(units)))
  s  <- units / sum(units[keep]) ; s[!keep] <- 0
  zc <- rep(0, length(score))
  sdv <- sd(score[keep]); mu <- mean(score[keep])
  if (!is.na(sdv) && sdv > 0) zc[keep] <- (score[keep] - mu) / sdv
  w  <- s * pmax(0, 1 - zc * beta)            # low score (neg zc) -> higher weight
  if (sum(w) == 0) w <- s
  T * w / sum(w)
}

# --- (a) MSA distribution over all MSA tracts (full units, score_msa) --------
base <- scores |>
  transmute(GEOID, in_city,
            units_full = tf$total_housing_units[match(GEOID, tf$GEOID)],
            area_frac  = tf$area_frac_in_city[match(GEOID, tf$GEOID)],
            units_adj  = adjusted_units,
            score_msa, score_city)

say_step("Distributing ", nrow(ahs), " repair types across MSA tracts (score-weighted, β=", beta, ", totals preserved)")
repair_types <- ahs$repair_type
msa_alloc <- sapply(repair_types, function(rt) {
  Tt <- ahs$msa_count[ahs$repair_type == rt]
  distribute_total(base$units_full, base$score_msa, Tt)
})
colnames(msa_alloc) <- repair_types

# --- (b) city subtotal per type = in-city portion of the MSA allocation ------
city_totals <- colSums(msa_alloc * base$area_frac)   # named vector by type
say_step("City repair subtotals (in-city portion of the MSA allocation):")
print(round(city_totals))

# --- (c) redistribute city subtotal across in-city tracts (score_city) -------
city_idx <- which(base$in_city)
city_alloc <- sapply(repair_types, function(rt)
  distribute_total(base$units_adj[city_idx], base$score_city[city_idx], city_totals[[rt]]))
colnames(city_alloc) <- repair_types

repairs_city <- as_tibble(city_alloc) |>
  mutate(GEOID = base$GEOID[city_idx], .before = 1) |>
  pivot_longer(-GEOID, names_to = "repair_type", values_to = "count")

# total preservation check
chk <- repairs_city |> group_by(repair_type) |> summarise(got = sum(count), .groups="drop") |>
  left_join(tibble(repair_type = names(city_totals), want = as.numeric(city_totals)), by="repair_type") |>
  mutate(diff = got - want)
say_kv("total-preservation max |diff|", signif(max(abs(chk$diff)), 3))

# --- homes needing repair: category max + 30% overlap, capped at units -------
say_step(sprintf("Collapsing to homes needing repair (Ext/Int/MEP category max, %.0f%% overlap, capped at units)",
                 100 * CFG$category_overlap))
cat_map <- setNames(ahs$category, ahs$repair_type)
overlap <- CFG$category_overlap

homes <- repairs_city |>
  mutate(category = cat_map[repair_type]) |>
  group_by(GEOID, category) |>
  summarise(cat_max = max(count), .groups = "drop") |>
  pivot_wider(names_from = category, values_from = cat_max, values_fill = 0) |>
  rename(ext = External, int = Internal, mep = MEP) |>
  left_join(base |> select(GEOID, units_adj), by = "GEOID") |>
  mutate(
    homes_needing_raw = (ext + int + mep) * (1 - overlap),
    homes_needing     = pmin(homes_needing_raw, units_adj)
  )

total_need  <- sum(homes$homes_needing)
total_units <- sum(base$units_adj[city_idx])
say_kv("city homes needing repair", fmt_int(total_need))
say_kv("adjusted city units", fmt_int(total_units))
say_kv("share of city stock", sprintf("%.1f%%", 100 * total_need / total_units))

saverds(repairs_city, "repairs_city.rds")
saverds(homes, "homes_needing_repair.rds")

# Citywide summary (consumed by the console write-up in stage 08).
summary_tbl <- tibble(
  metric = c("total homes needing repair", "total city housing units",
             "share of city homes needing repair (%)"),
  value  = c(round(total_need), round(total_units), round(100 * total_need / total_units, 1)))
saverds(summary_tbl, "summary")
say_done("05")

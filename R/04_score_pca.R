# =============================================================================
# 04_score_pca.R - Stage 1d: z-score the features, orient them so higher =
# better housing quality, and combine via PCA (PC1 loadings = weights) into a
# single weighted score. Run twice: MSA (4 features) and City (7 features).
# Convention: LOW final score = POORER housing quality (matches the report maps).
# Outputs: in-memory `scores.rds` and `pca_weights.rds` objects
# =============================================================================

if (!exists("CFG")) source("R/00_setup.R")   # run from project root

say_head("04", "Z-scores + PCA weighting")
say_step("Orienting z-scores (higher = better quality) and taking PC1 loadings as weights")
tf  <- loadrds("tract_features.rds")
dir <- unlist(CFG$feature_direction)

# Build an oriented z-score matrix for a set of features on a set of rows.
# NA feature values are imputed to the (oriented) mean, i.e. z = 0.
oriented_z <- function(df, feats) {
  m <- sapply(feats, function(f) {
    x <- df[[f]]
    if (f == "inspection_mean") x[is.na(x)] <- mean(x, na.rm = TRUE)  # city-mean impute (report)
    z <- zscore(x) * dir[[f]]
    z[is.na(z)] <- 0
    z
  })
  matrix(m, nrow = nrow(df), dimnames = list(NULL, feats))
}

# PCA score: PC1 loadings as weights; sign oriented, higher score = better.
pca_score <- function(df, feats) {
  Z  <- oriented_z(df, feats)
  pc <- prcomp(Z, center = TRUE, scale. = FALSE)
  w  <- pc$rotation[, 1]
  if (sum(w) < 0) w <- -w                    # point weights toward "better"
  score <- as.numeric(Z %*% w)
  list(
    scores  = tibble(GEOID = df$GEOID, score = score),
    weights = w,
    var_explained = (pc$sdev^2 / sum(pc$sdev^2))[1]
  )
}

# --- MSA analysis: all tracts, 4 features ------------------------------------
msa <- pca_score(tf, CFG$msa_features)
say_step(sprintf("MSA PCA: %s tracts · %d features · PC1 explains %.1f%% of variance",
                 fmt_int(nrow(tf)), length(CFG$msa_features), 100 * msa$var_explained))

# --- City analysis: in-city tracts, 7 features -------------------------------
tf_city <- tf |> filter(in_city)
city <- pca_score(tf_city, CFG$city_features)
say_step(sprintf("City PCA: %s tracts · %d features · PC1 explains %.1f%% of variance",
                 fmt_int(nrow(tf_city)), length(CFG$city_features), 100 * city$var_explained))

scores <- tf |>
  select(GEOID, in_city, total_housing_units, adjusted_units) |>
  left_join(msa$scores  |> rename(score_msa  = score), by = "GEOID") |>
  left_join(city$scores |> rename(score_city = score), by = "GEOID")

weights <- bind_rows(
  tibble(analysis = sprintf("MSA (%d feature)", length(CFG$msa_features)),
         feature = names(msa$weights),  weight = as.numeric(msa$weights)),
  tibble(analysis = sprintf("City (%d feature)", length(CFG$city_features)),
         feature = names(city$weights), weight = as.numeric(city$weights))
)

say_step("PCA feature weights (PC1):")
print(as_tibble(weights), n = nrow(weights))

saverds(scores,  "scores.rds")
saverds(weights, "pca_weights.rds")
say_done("04")

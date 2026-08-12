# =============================================================================
# 00_setup.R - Shared setup for the Repairing Dallas housing-quality rebuild.
# Sourced by every stage script. Loads libraries, config, geographies, helpers.
# =============================================================================

suppressMessages({
  library(yaml); library(dplyr); library(tidyr); library(readr)
  library(stringr); library(purrr); library(sf); library(httr2)
})

# --- Paths -------------------------------------------------------------------
# Resolve project root (dir containing config/config.yml) by walking up from cwd.
find_root <- function(start = getwd()) {
  d <- normalizePath(start, mustWork = FALSE)
  repeat {
    if (file.exists(file.path(d, "config/config.yml"))) return(d)
    parent <- dirname(d)
    if (identical(parent, d)) return(start)  # hit filesystem root
    d <- parent
  }
}
ROOT <- find_root()

P <- function(...) file.path(ROOT, ...)
# Source data + the geography download cache live under data/raw. The pipeline
# no longer writes any deliverables (tables/figures/writeups) or intermediate
# .rds files — every stage passes results in memory (see the store below).
DIR_RAW  <- P("data/raw")
dir.create(DIR_RAW, recursive = TRUE, showWarnings = FALSE)

# --- Config ------------------------------------------------------------------
CFG <- yaml::read_yaml(P("config/config.yml"))$default

# Census API key: env var wins, else config (optional for some pulls).
CENSUS_KEY <- Sys.getenv("CENSUS_API_KEY", unset = NA_character_)

sf::sf_use_s2(TRUE)
options(tigris_use_cache = TRUE)

# --- Console reporting -------------------------------------------------------
# Dependency-free, consistent pretty-printing for the stage scripts. Everything
# goes through message() (stderr) so it shows both interactively and in the
# run_all.R logs. The look:
#
#   -- [01] ACS tract features ------------------------------------------------
#     * Pulling ACS 2019-2023 tract features for the MSA...
#       MSA tracts ............ 1,494
#       median income ......... $18,304 - $250,001
#     v saved data/processed/acs_features.rds
#   -- [01] done --------------------------------------------------------------
CONSOLE_WIDTH <- 78

# Number/range formatters used in the write-ups.
fmt_int <- function(x) formatC(round(as.numeric(x)), format = "d", big.mark = ",")
fmt_rng <- function(x) paste0(fmt_int(min(x, na.rm = TRUE)), " – ",
                              fmt_int(max(x, na.rm = TRUE)))

# Stage banner and matching footer (rules padded to a fixed width).
say_head <- function(id, title) {
  bar <- paste0("── [", id, "] ", title, " ")
  message("")
  message(bar, strrep("─", max(3L, CONSOLE_WIDTH - nchar(bar))))
}
say_done <- function(id, extra = NULL) {
  bar <- paste0("── [", id, "] done",
                if (!is.null(extra)) paste0(" · ", extra), " ")
  message(bar, strrep("─", max(3L, CONSOLE_WIDTH - nchar(bar))))
}

# Line kinds:  * step   ! attention/skip   v success
say_step <- function(...) message("  • ", ...)
say_note <- function(...) message("  ! ", ...)
say_ok   <- function(...) message("  ✓ ", ...)

# Aligned "label ....... value" detail line, nested under a step.
say_kv <- function(label, value, width = 24) {
  lab <- paste0(label, " ")
  message("      ", lab, strrep(".", max(3L, width - nchar(lab))), " ", value)
}

# --- Helpers -----------------------------------------------------------------

# Pull ACS 5-year variables for all tracts in the given counties.
# Returns tibble: GEOID + one column per named variable (numeric).
acs_pull <- function(vars, counties, year = CFG$acs_year,
                     dataset = CFG$acs_dataset, state = CFG$state_fips,
                     key = CENSUS_KEY) {
  if (is.na(key) || !nzchar(key))
    stop("CENSUS_API_KEY is not set. Get a free key at ",
         "https://api.census.gov/data/key_signup.html and put it in .Renviron ",
         "as CENSUS_API_KEY=... (the Census API no longer allows keyless requests).")
  base <- sprintf("https://api.census.gov/data/%d/%s", year, dataset)
  # Detail-table variables are requested with the estimate suffix "E"
  # (e.g. B19013_001 -> B19013_001E). Config holds the base codes.
  # The Census API caps a request at 50 variables, so batch into groups of 45.
  pull_batch <- function(vb) {
    api_codes <- paste0(unname(vb), "E")
    get_str <- paste(c("NAME", api_codes), collapse = ",")
    pull_one <- function(cty) {
      req <- request(base) |>
        req_url_query(get = get_str, `for` = "tract:*") |>
        # Census requires the `in` clause repeated (state then county); httr2
        # overwrites duplicate keys, so pass both via .multi = "explode".
        req_url_query(`in` = c(sprintf("state:%s", state), sprintf("county:%s", cty)),
                      .multi = "explode") |>
        req_url_query(key = key)
      resp <- req_perform(req)
      # Census sends JSON with a text/html content-type; parse the string.
      m <- jsonlite::fromJSON(resp_body_string(resp))  # matrix: header + rows
      df <- as.data.frame(m[-1, , drop = FALSE], stringsAsFactors = FALSE)
      names(df) <- m[1, ]
      df
    }
    raw <- map_dfr(counties, pull_one)
    out <- raw |>
      mutate(GEOID = paste0(state, county, tract)) |>
      select(GEOID, all_of(api_codes))
    names(out)[match(api_codes, names(out))] <- names(vb)
    out
  }
  batches <- split(vars, ceiling(seq_along(vars) / 45))
  out <- purrr::reduce(lapply(batches, pull_batch),
                       function(a, b) dplyr::left_join(a, b, by = "GEOID"))
  out |> mutate(across(-GEOID, ~ suppressWarnings(as.numeric(.x))))
}

# Census values use large negative sentinels for missing/na; scrub them.
scrub_census <- function(x) ifelse(!is.na(x) & x <= -666666, NA_real_, x)

# z-score (population sd, NA-safe).
zscore <- function(x) {
  mu <- mean(x, na.rm = TRUE); sdv <- sd(x, na.rm = TRUE)
  if (is.na(sdv) || sdv == 0) return(rep(0, length(x)))
  (x - mu) / sdv
}

# In-memory pipeline store. Stages hand results to each other through here
# instead of writing/reading data/processed/*.rds — nothing touches disk, so the
# pipeline must be run in order in one session (via run_all.R or by sourcing the
# stages sequentially). saverds/loadrds keep their old names/call sites; only the
# backing changed from disk to this environment.
.STORE <- new.env(parent = emptyenv())
saverds <- function(obj, name) {
  assign(name, obj, envir = .STORE); say_ok("computed ", name); invisible(name)
}
loadrds <- function(name) {
  if (!exists(name, envir = .STORE, inherits = FALSE))
    stop("pipeline object '", name, "' is not in memory. Run the earlier stages ",
         "first in the same session (e.g. `Rscript run_all.R`).")
  get(name, envir = .STORE)
}

# Projected CRS for area/geometry work in the Dallas area (NAD83 / Texas North
# Central, ftUS). Lat/lon inputs are WGS84 (4326); join in 4326, project for area.
CRS_PROJ <- 2276

# MSA tract polygons (cartographic boundary), cached to data/raw/tracts_sf.rds.
get_tracts_sf <- function() {
  cache <- file.path(DIR_RAW, "tracts_sf.rds")
  if (file.exists(cache)) return(readRDS(cache))
  suppressMessages(library(tigris))
  tr <- map(CFG$msa_county_fips, function(cty)
    tigris::tracts(state = CFG$state_fips, county = cty,
                   year = CFG$acs_year, cb = TRUE, progress_bar = FALSE)) |>
    bind_rows() |>
    st_transform(4326) |>
    transmute(GEOID = GEOID, geometry)
  saveRDS(tr, cache); tr
}

# City of Dallas boundary polygon, cached to data/raw/city_sf.rds.
get_city_sf <- function() {
  cache <- file.path(DIR_RAW, "city_sf.rds")
  if (file.exists(cache)) return(readRDS(cache))
  suppressMessages(library(tigris))
  pl <- tigris::places(state = CFG$state_fips, year = CFG$acs_year,
                       cb = TRUE, progress_bar = FALSE) |>
    filter(PLACEFP == CFG$city_place_fips) |>
    st_transform(4326)
  saveRDS(pl, cache); pl
}

say_head("00", "Setup")
say_kv("project root", ROOT)
say_kv("ACS dataset", paste0(CFG$acs_dataset, " ", CFG$acs_year))
say_kv("MSA counties", paste(CFG$msa_county_fips, collapse = ", "))
if (is.na(CENSUS_KEY) || !nzchar(CENSUS_KEY)) {
  say_note("Census API key MISSING — ACS pulls in stages 01/06 will stop with an error")
} else {
  say_kv("Census API key", "set")
}
say_done("00", "environment ready")

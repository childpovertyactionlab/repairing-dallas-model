# =============================================================================
# fetch_ahs.R - Real AHS repair counts for the Dallas-Fort Worth MSA (CBSA
# 19100) from the 2023 AHS NATIONAL PUF microdata. Tabulates housing units with
# each repair-type problem by summing the survey weight (WEIGHT), overall and by
# tenure (owner/renter). Feeds the spatial model (which handles metro->city).
#
# Crosswalk (repair type -> AHS variable(s) + "problem" condition), from the
# 2023 AHS value-label codebook. Matches the original study's Figure 3.1 items;
# "No CO detector" has no 2023 equivalent and is omitted (documented).
#   Inputs:  data/raw/ahs/ahs2023n.csv  (national flat PUF)
#   Outputs: config/ahs_repairs.csv                 (repair_type, category, msa_count)
#            config/ahs_repairs_by_tenure.csv       (repair_type, owner_count, renter_count)
# Run:  Rscript R/fetch_ahs.R
# =============================================================================

if (!exists("CFG")) source("R/00_setup.R")   # run from project root
suppressMessages(library(readr))

AHS <- P("data/raw/ahs/ahs2023n.csv")
DFW <- "19100"

# --- crosswalk: repair type -> (category, problem predicate on cleaned cols) --
# Each predicate takes the cleaned data frame `x` and returns a logical vector.
X <- list(
  "Facade"                              = list("External", function(x) x$WALLSIDE=="1"),
  "Roof"                                = list("External", function(x) x$ROOFHOLE=="1" | x$ROOFSAG=="1"),
  "Windows"                             = list("External", function(x) x$WINBROKE=="1" | x$WINBOARD=="1"),
  "Floor"                               = list("Internal", function(x) x$FLOORHOLE=="1"),
  "Interior Walls"                      = list("Internal", function(x) x$WALLCRACK=="1" | x$PAINTPEEL=="1"),
  "Pests and Mold"                      = list("Internal", function(x) x$ROACH %in% c("1","2","3","4") | x$RODENT %in% c("1","2","3","4") | x$MOLDBATH=="1" | x$MOLDKITCH=="1"),
  "Foundation"                          = list("Internal", function(x) x$FNDCRUMB=="1"),
  "Structural"                          = list("Internal", function(x) x$WALLSLOPE=="1"),
  "Absence of Air conditioning"         = list("MEP",      function(x) x$ACPRIMARY=="12"),
  "Absence of Heating"                  = list("MEP",      function(x) x$COLD=="1"),
  "Plumbing"                            = list("MEP",      function(x) x$LEAKI=="1" | x$LEAKO=="1"),
  # PLUGS is phrased positively (working outlets in all rooms?): 1=Yes(good), 2=No(problem).
  "Electrical"                          = list("MEP",      function(x) x$NOWIRE %in% c("2","3") | x$PLUGS=="2" | x$FUSEBLOW %in% c("1","2","3","4")),
  "Toilet/Bathroom"                     = list("MEP",      function(x) x$NOTOIL=="1"),
  "Absence of carbon monoxide detector" = list("MEP",     function(x) rep(FALSE, nrow(x)))  # no 2023 AHS equivalent
)

need_cols <- c("OMB13CBSA","TENURE","WEIGHT","WALLSIDE","ROOFHOLE","ROOFSAG","WINBROKE",
  "WINBOARD","FLOORHOLE","WALLCRACK","PAINTPEEL","ROACH","RODENT","MOLDBATH","MOLDKITCH",
  "FNDCRUMB","WALLSLOPE","ACPRIMARY","COLD","LEAKI","LEAKO","NOWIRE","PLUGS","FUSEBLOW","NOTOIL")

message("[ahs] reading national PUF (selected cols)...")
con <- file(AHS, "r"); hdr <- gsub("'","", strsplit(readLines(con,1),",")[[1]]); close(con)
cc <- rep("NULL", length(hdr)); cc[hdr %in% need_cols] <- "character"
raw <- read.csv(AHS, colClasses = cc, check.names = FALSE)
names(raw) <- gsub("'","", names(raw))
x <- as.data.frame(lapply(raw, function(v) gsub("'","", v)), stringsAsFactors = FALSE)
x$WEIGHT <- as.numeric(x$WEIGHT)
x <- x[x$OMB13CBSA == DFW, ]
message("  DFW records: ", nrow(x), " | weighted units: ", format(round(sum(x$WEIGHT)), big.mark=","))

# tenure: 1=Owner, 2=Renter, 3=Occupied w/o rent (grouped with renter)
is_owner  <- x$TENURE == "1"
is_renter <- x$TENURE %in% c("2","3")

# --- tabulate each repair type ----------------------------------------------
res <- purrr::imap_dfr(X, function(spec, type) {
  hit <- spec[[2]](x)
  hit[is.na(hit)] <- FALSE
  tibble(repair_type = type, category = spec[[1]],
         msa_count    = round(sum(x$WEIGHT[hit])),
         owner_count  = round(sum(x$WEIGHT[hit & is_owner])),
         renter_count = round(sum(x$WEIGHT[hit & is_renter])))
})

# --- validate against the original study's Figure 3.1 (in thousands) --------
fig31 <- c(Facade=96.3, Roof=95.3, Windows=153.4, Floor=49.3, Foundation=190.9,
  "Interior Walls"=253.4, "Toilet/Bathroom"=50.4, Structural=174.1,
  "Absence of Air conditioning"=41.5, "Absence of Heating"=375.3, Plumbing=147.9,
  Electrical=379.6, "Pests and Mold"=624.9)   # Plumbing~=water supply+plumbing
val <- res |> mutate(fig31_k = round(fig31[repair_type],1),
                     ours_k = round(msa_count/1000,1))
cat("\n=== 2023 DFW AHS counts (000s) vs original Figure 3.1 (000s) ===\n")
print(val |> select(repair_type, category, ours_k, fig31_k, owner_k=owner_count, renter_k=renter_count) |>
      mutate(owner_k=round(owner_k/1000,1), renter_k=round(renter_k/1000,1)), n=20)

# --- write outputs -----------------------------------------------------------
write_csv(res |> transmute(repair_type, category, msa_count,
          source_note = "2023 AHS national PUF, DFW CBSA 19100, weighted"),
          P("config/ahs_repairs.csv"))
write_csv(res |> select(repair_type, category, owner_count, renter_count),
          P("config/ahs_repairs_by_tenure.csv"))
message("\n[ahs] wrote config/ahs_repairs.csv and config/ahs_repairs_by_tenure.csv")
message("NOTE: 'No CO detector' omitted (no 2023 AHS variable). Counts are weighted MSA units.")

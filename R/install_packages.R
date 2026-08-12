# Install the packages this pipeline needs. Run once: Rscript R/install_packages.R
options(repos = c(CRAN = "https://cloud.r-project.org"))
pkgs <- c("yaml", "jsonlite", "httr2", "dplyr", "tidyr", "readr", "stringr",
          "purrr", "ggplot2", "sf", "tigris", "nanoparquet")
for (p in pkgs) if (!requireNamespace(p, quietly = TRUE)) install.packages(p)
cat("Installed check:\n")
for (p in pkgs) cat(sprintf("  %-12s %s\n", p, requireNamespace(p, quietly = TRUE)))

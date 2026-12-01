# =============================================================================
# power_analysis_final.R
# ESPM 231 Final Packet - Isabela Tapia-Jaramillo
#
# Updated from Assignment 2 (Step09_power/power_analysis_rq1.R) after
# instructor feedback:
#   1. More covariates. The model now also controls for group norms,
#      trust in the research team, block order (randomized) and enumerator
#      (fixed effect). 24 terms in total = 5 focal + 19 covariates.
#   3. Four enumerators instead of three; recruitment stays at 450.
#   2. Weaker interactions. In field data, interactions are usually much
#      smaller than main effects, so the attendance simulation now gives the
#      interaction terms HALF the main effect on the log-odds scale
#      (OR 1.44 for main effects -> OR 1.20 for interactions).
#
#   Model 1 (intention, linear) and Model 2 (attendance, logistic):
#     Y = identity + trust + RV + RV x trust + identity x trust + covariates
#   Covariates (19 terms): area (1), origin (1), occupation (7 categories ->
#     6 dummies), age, gender, education, years in Galapagos (4), barrier
#     count (1), group norms (1), trust in the research team (1),
#     block order (1), enumerator (4 enumerators -> 3 dummies).
#
# Run from the repository root:
#   Rscript ESPM231_Final_Packet/power/power_analysis_final.R
# =============================================================================

for (pkg in c("pwr", "MASS")) {
  if (!requireNamespace(pkg, quietly = TRUE))
    install.packages(pkg, repos = "https://cloud.r-project.org")
}
library(pwr)

out_dir <- file.path("ESPM231_Final_Packet", "power", "output")
dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)
sink(file.path(out_dir, "power_results_final.txt"), split = TRUE)
cat("R version:", R.version.string, "| pwr", as.character(packageVersion("pwr")),
    "| MASS", as.character(packageVersion("MASS")), "\n\n")

# ---- 1. Assumptions ----------------------------------------------------------
alpha <- 0.05; power <- 0.80
k     <- 24                                   # 5 focal + 19 covariates
d_to_or <- function(d) exp(d * pi / sqrt(3))  # Chinn (2000)
or_main <- d_to_or(0.20)                      # SESOI, Cohen (1988): OR = 1.44
or_int_full <- or_main                        # Assignment 2 assumption
or_int_half <- exp(log(or_main) / 2)          # instructor feedback: OR = 1.20
attend_rate  <- 0.30   # my estimate from working in conservation in Galapagos
r_predictors <- 0.30   # correlation among identity, trust, RV, norms and
                       # trust in the team (assumption; checked in the pilot)
nonresponse  <- 0.05
n_sims <- 1000
set.seed(2026)

cat("=== Assumptions ===\n")
cat(sprintf("alpha = %.2f (two-sided) | power = %.2f | k = %d terms\n", alpha, power, k))
cat(sprintf("Main effects: OR = %.2f per SD | interactions: OR = %.2f (full) or %.2f (half)\n",
            or_main, or_int_full, or_int_half))
cat(sprintf("Attendance = %.0f%% | r among focal predictors = %.2f | non-response = %.0f%%\n\n",
            100 * attend_rate, r_predictors, 100 * nonresponse))

# ---- 2. Model 1: intention (linear) ------------------------------------------
v <- pwr.f2.test(u = 1, f2 = 0.02, sig.level = alpha, power = power)$v
N_intention <- ceiling(v) + k + 1
cat("=== Model 1: intention (pwr.f2.test, one tested term, f2 = .02) ===\n")
cat(sprintf("k = %d -> N = %d (Assignment 2, k = 18: N = 412)\n\n", k, N_intention))

# ---- 3. Model 2: attendance (logistic) - simulation ---------------------------
sim_once <- function(N, or_int) {
  S <- matrix(r_predictors, 5, 5); diag(S) <- 1
  X <- MASS::mvrnorm(N, rep(0, 5), S)
  id <- X[, 1]; tr <- X[, 2]; rv <- X[, 3]; norms <- X[, 4]; team <- X[, 5]
  occ  <- factor(sample(1:7, N, TRUE)); enum <- factor(sample(1:4, N, TRUE))
  area <- rbinom(N, 1, .5); orig <- rbinom(N, 1, .5); order <- rbinom(N, 1, .5)
  age  <- rnorm(N); gen <- rbinom(N, 1, .5); edu <- rnorm(N); yrs <- rnorm(N)
  bar  <- rpois(N, 1.5)
  eta <- qlogis(attend_rate) + log(or_main) * (id + tr + rv) +
         log(or_int) * (rv * tr + id * tr)
  y <- rbinom(N, 1, plogis(eta))
  p <- coef(summary(glm(y ~ id + tr + rv + rv:tr + id:tr + occ + area + orig +
                          age + gen + edu + yrs + bar + norms + team + order + enum,
                        family = binomial)))[, 4]
  c(H1b_rv = p[["rv"]] < alpha, H2b_identity = p[["id"]] < alpha,
    H4b_trust = p[["tr"]] < alpha, H3b_rv_x_trust = p[["tr:rv"]] < alpha,
    id_x_trust = p[["id:tr"]] < alpha)
}
run_grid <- function(Ns, or_int, label) {
  do.call(rbind, lapply(Ns, function(N) {
    pw <- rowMeans(replicate(n_sims, sim_once(N, or_int)))
    data.frame(interaction = label, N = N, t(round(pw, 2)), check.names = FALSE)
  }))
}
cat(sprintf("=== Model 2: attendance (logistic; %d simulations per row) ===\n", n_sims))
full <- run_grid(seq(400, 550, by = 25), or_int_full, "full (OR 1.44)")
half <- run_grid(c(425, 475, 800, 1200, 1600, 2000, 2400), or_int_half, "half (OR 1.20)")
res <- rbind(full, half); print(res, row.names = FALSE)

N_main <- min(full$N[pmin(full$H1b_rv, full$H2b_identity, full$H4b_trust) >= power])
N_h3b_full <- min(full$N[full$H3b_rv_x_trust >= power])
N_h3b_half <- if (any(half$H3b_rv_x_trust >= power)) min(half$N[half$H3b_rv_x_trust >= power]) else NA

# ---- 4. Decision ---------------------------------------------------------------
N_needed  <- max(N_intention, N_main, N_h3b_full)
N_recruit <- 450                              # minimum needed (see above)
N_analysable <- floor(N_recruit * (1 - nonresponse))
cat("\n=== Sample size decision ===\n")
cat(sprintf("Intention model (k = %d): %d\n", k, N_intention))
cat(sprintf("Attendance, main effects H1b, H2b, H4b (OR 1.44): %d\n", N_main))
cat(sprintf("Attendance, H3b if the interaction is as strong as main effects: %d\n", N_h3b_full))
cat(sprintf("Attendance, H3b if the interaction is half as strong: %s\n",
            ifelse(is.na(N_h3b_half), "more than 2400", N_h3b_half)))
cat(sprintf("Minimum analysable N needed = %d -> minimum recruitment %d\n", N_needed, ceiling(N_needed / (1 - nonresponse) / 5) * 5))
cat(sprintf("Planned recruitment = %d -> about %d analysable surveys (5%% non-response)\n", N_recruit, N_analysable))
cat(sprintf("Field effort: 4 enumerators x ~8 surveys/day -> ~%d field days\n", ceiling(N_recruit / 32)))
fp <- full[full$N == 425, ]
cat(sprintf("Power at N = 425, interaction as strong as main effects: H1b %.2f | H2b %.2f | H4b %.2f | H3b %.2f\n", fp$H1b_rv, fp$H2b_identity, fp$H4b_trust, fp$H3b_rv_x_trust))
hb <- half$H3b_rv_x_trust[half$N == 425]
cat(sprintf("Power for H3b at N = 425 if the interaction is half as strong: %.2f\n", hb))
sink()

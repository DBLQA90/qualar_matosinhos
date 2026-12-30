# Guarda o que as fontes apagam ou reescrevem. Só dados ambientais públicos: NUNCA pôr aqui dados da ULSM.
#   Rscript recolher_ipma.R <pasta de saída>
# Cada fonte é independente: se uma falhar, as outras são guardadas na mesma.
library(jsonlite)
SAIDA <- commandArgs(TRUE)[1]; if (is.na(SAIDA)) SAIDA <- "dados"
dir.create(SAIDA, showWarnings = FALSE, recursive = TRUE)
AGORA <- format(Sys.time(), "%Y-%m-%dT%H:%M:%SZ", tz = "UTC")
HOJE  <- as.Date(format(Sys.time(), tz = "Europe/Lisbon"))
IPMA  <- "https://api.ipma.pt/open-data/"
ESTACOES <- c("1210649" = "sgens", "1200545" = "prubras", "1240903" = "massarelos", "1240546" = "spilar")
options(timeout = 45)

# O IPMA falha por vezes a partir do GitHub: 5 tentativas, com espera crescente.
descarregar <- function(url, n = 5) {
  for (i in seq_len(n)) {
    f <- tempfile()
    ok <- tryCatch({ suppressWarnings(download.file(url, f, quiet = TRUE, mode = "wb")) == 0 && file.size(f) > 0 }, error = function(e) FALSE)
    if (ok) return(f)
    if (i < n) Sys.sleep(10 * i)
  }
  stop("sem resposta de ", url)
}
juntar <- function(novo, nome, chave, primeiro = FALSE) {
  f <- file.path(SAIDA, nome); novo[] <- lapply(novo, as.character); n0 <- 0
  if (file.exists(f)) {
    ja <- read.csv(f, colClasses = "character", na.strings = ""); n0 <- nrow(ja)
    novo <- if (primeiro) rbind(ja, novo[names(ja)]) else rbind(novo[names(ja)], ja)
  }
  k <- do.call(paste, c(novo[chave], sep = "|")); novo <- novo[!duplicated(k), ]
  novo <- novo[do.call(order, novo[chave]), ]
  tmp <- paste0(f, ".tmp"); write.csv(novo, tmp, row.names = FALSE, na = "", quote = FALSE); file.rename(tmp, f)
  cat(sprintf("%-26s %d linhas (+%d)\n", nome, nrow(novo), nrow(novo) - n0))
}
num <- function(x) { x <- if (is.null(x)) NA_real_ else as.numeric(x); if (!is.na(x) && x == -99) NA_real_ else x }

estacoes <- function() {
  o <- fromJSON(descarregar(paste0(IPMA, "observation/meteorology/stations/observations.json")), simplifyVector = FALSE)
  l <- list()
  for (h in names(o)) for (id in names(ESTACOES)) { v <- o[[h]][[id]]; if (is.null(v)) next
    l[[length(l) + 1]] <- data.frame(hora_utc = h, estacao = ESTACOES[[id]], temp = num(v$temperatura), hr = num(v$humidade),
      vento_kmh = num(v$intensidadeVentoKM), pressao = num(v$pressao), prec = num(v$precAcumulada), rad_kjm2 = num(v$radiacao)) }
  x <- do.call(rbind, l)
  for (a in unique(substr(x$hora_utc, 1, 4))) juntar(x[substr(x$hora_utc, 1, 4) == a, ], sprintf("estacoes_%s.csv", a), c("hora_utc", "estacao"))
}
avisos <- function() {
  a <- fromJSON(descarregar(paste0(IPMA, "forecast/warnings/warnings_www.json"))); a <- a[a$idAreaAviso == "PTO", ]
  juntar(data.frame(tipo = a$awarenessTypeName, inicio = a$startTime, fim = a$endTime, nivel = a$awarenessLevelID, primeira_recolha = AGORA),
         "avisos_porto.csv", c("inicio", "fim", "tipo", "nivel"), primeiro = TRUE)
}
concelho <- function() {
  le <- function(u) { l <- readLines(descarregar(paste0(IPMA, "observation/climate/", u)), warn = FALSE); read.csv(text = c(l[1], l[grepl(",1308,", l)])) }
  t <- le("temperature/t2m-p1d-continental-obssup-idw-concelhos-20d.csv"); p <- le("precipitation/prec-p1d-continental-obssup-idw-concelhos-20d.csv")
  x <- merge(data.frame(data = substr(t$time, 1, 10), ipma_tmed = t$mean_meant2m, ipma_tmin = t$mean_mint2m, ipma_tmax = t$mean_maxt2m),
             data.frame(data = substr(p$time, 1, 10), ipma_prec = p$mean_tp), all = TRUE)
  juntar(x, "concelho_matosinhos.csv", "data")
}
# FRIESA: os últimos 9 dias são previsão e mudam; guarda-se a versão de cada dia de recolha.
friesa <- function() {
  x <- read.csv(descarregar(paste0("https://transparencia.sns.gov.pt/api/explore/v2.1/catalog/datasets/indice-friesa/exports/csv?delimiter=%2C&where=data%3E%3Ddate%27", HOJE - 9, "%27")), fileEncoding = "UTF-8-BOM")
  if (!nrow(x)) return(cat("FRIESA: sem dados (fora de época)\n"))
  juntar(data.frame(recolha = HOJE, data = substr(x$data, 1, 10), friesa = x$porto, friesa_65 = x$porto65), "friesa_versoes.csv", c("recolha", "data"))
}

falhas <- character()
for (f in c("estacoes", "avisos", "concelho", "friesa"))
  tryCatch(get(f)(), error = function(e) { falhas <<- c(falhas, f); cat("FALHOU", f, "-", conditionMessage(e), "\n") })
writeLines(c(paste("ultima_recolha:", AGORA), paste("falhas:", if (length(falhas)) paste(falhas, collapse = ", ") else "nenhuma")), file.path(SAIDA, "estado.txt"))
if (length(falhas) == 4) quit(status = 1)

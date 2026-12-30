#' Upload to nflverse release
#'
#' @param files vector of filepaths to upload
#' @param tag release name
#' @param ... currently not used
#' @param repo repository to upload to, default: `"nflverse/nflverse-data"`
#' @param overwrite If `TRUE` (the default) existing files will be overwritten
#' @param timestamp If `TRUE` (the default), also upload the release timestamp
#'   files `timestamp.txt` and `timestamp.json`. Set to `FALSE` when uploading
#'   many files to the same release in one session and call
#'   [nflverse_upload_timestamp()] once at the end. Every replaced asset costs
#'   two requests against GitHub's secondary rate limit.
#'
#' @export
nflverse_upload <- function(files, tag, ..., repo = "nflverse/nflverse-data", overwrite = TRUE, timestamp = TRUE){
  # append timestamp files to the actual files to upload
  # timestamp will be right BEFORE the upload begins instead of afterwards
  # but it won't be released at all if the upload breaks
  if (isTRUE(timestamp)) files <- c(files, create_timestamp_file())

  gh_cli_release_upload(files = files, tag = tag, repo = repo, overwrite = overwrite)
}

#' Upload release timestamp
#'
#' Uploads `timestamp.txt` and `timestamp.json` with the current time to a
#' release. Use this after uploading several files with `timestamp = FALSE`.
#'
#' @inheritParams nflverse_upload
#' @export
nflverse_upload_timestamp <- function(tag, ..., repo = "nflverse/nflverse-data"){
  gh_cli_release_upload(files = create_timestamp_file(), tag = tag, repo = repo, overwrite = TRUE)
}

create_timestamp_file <- function(){
  temp_dir <- tempdir(check = TRUE)

  update_time <- format(Sys.time(), tz = nflreadr::nflverse_data_timezone, usetz = TRUE)
  writeLines(update_time, file.path(temp_dir, "timestamp.txt"))

  list(last_updated = update_time) |>
    jsonlite::toJSON(auto_unbox = TRUE) |>
    writeLines(file.path(temp_dir,"timestamp.json"))

  timestamp_files <- file.path(temp_dir, c("timestamp.txt", "timestamp.json"))

  timestamp_files
}

#' Save files to nflverse release
#'
#' This functions attaches nflverse attributes like type and timestamp, saves
#' data to a temporary directory in all of csv, rds, and parquet formats,
#' and then uploads to nflverse-data repository for a specified release tag.
#'
#' @param data_frame data_frame to save
#' @param file_name file_name to upload as, without the file extension
#' @param nflverse_type metadata: name/information to add to data
#' @param release_tag name of release to upload to
#' @param file_types one or more of `"rds", "csv", "parquet", "csv.gz"`
#' @param repo repository to upload to, default: `"nflverse/nflverse-data"`
#' @inheritParams nflverse_upload
#'
#' @export
nflverse_save <- function(data_frame,
                          file_name,
                          nflverse_type,
                          release_tag,
                          file_types = c("rds", "csv", "parquet", "csv.gz"),
                          repo = "nflverse/nflverse-data",
                          timestamp = TRUE) {
  stopifnot(
    is.data.frame(data_frame),
    is.character(file_name) && length(file_name) == 1,
    is.character(nflverse_type) && length(nflverse_type) == 1,
    is.character(release_tag) && length(release_tag) == 1,
    is.character(file_types) && length(file_types) >= 1,
    is.character(repo) && length(repo) == 1
  )

  if ("season" %in% names(data_frame)) data_frame$season <- as.integer(data_frame$season)
  if ("week" %in% names(data_frame)) data_frame$week <- as.integer(data_frame$week)

  attr(data_frame, "nflverse_type") <- nflverse_type
  attr(data_frame, "nflverse_timestamp") <- format(Sys.time(), tz = nflreadr::nflverse_data_timezone, usetz = TRUE)

  temp_dir <- tempdir(check = TRUE)
  ft <- rlang::arg_match(file_types,
    values = c("rds", "csv", "csv.gz", "parquet"),
    multiple = TRUE
  )

  if ("rds" %in% ft) saveRDS(data_frame, file.path(temp_dir, paste0(file_name, ".rds")))
  if ("csv" %in% ft) data.table::fwrite(data_frame, file.path(temp_dir, paste0(file_name, ".csv")))
  if ("csv.gz" %in% ft) data.table::fwrite(data_frame, file.path(temp_dir, paste0(file_name, ".csv.gz")))
  if ("parquet" %in% ft) {
    d <- arrow::as_arrow_table(data_frame)
    d$metadata$nflverse_type <- d$metadata$r$attributes$nflverse_type
    d$metadata$nflverse_timestamp <- d$metadata$r$attributes$nflverse_timestamp
    # Python can't read R attributes, so write package versions as plain strings, too.
    # nflreadpy.get_metadata() returns all entries starting with "nflverse_"
    for (v in grep("_version$", names(attributes(data_frame)), value = TRUE)) {
      d$metadata[[paste0("nflverse_", v)]] <- as.character(attr(data_frame, v, exact = TRUE))
    }
    arrow::write_parquet(d, file.path(temp_dir, paste0(file_name, ".parquet")))
  }

  .filetypes <- paste0(".", ft)

  .file_names <- file.path(temp_dir, paste0(file_name, .filetypes))

  nflverse_upload(.file_names, tag = release_tag, repo = repo, timestamp = timestamp)
}

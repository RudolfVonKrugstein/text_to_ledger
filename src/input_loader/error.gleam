import description.{type Description}
import paperless_api/error as api_error
import simplifile

pub type InputLoaderError {
  ReadDirectoryError(path: String, error: simplifile.FileError)
  PaperlessApiError(api_error.PaperlessApiError)
}

/// Describe the error.
pub fn describe(e: InputLoaderError) -> Description {
  case e {
    ReadDirectoryError(path:, error:) ->
      description.new("unable to read input directory")
      |> description.with("path", path)
      |> description.with("reason", simplifile.describe_error(error))
    PaperlessApiError(error) ->
      description.new("error with the paperless API")
      |> description.with("reason", api_error.string(error))
  }
}

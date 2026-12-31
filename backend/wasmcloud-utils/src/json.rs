/// Where and how JSON failed to parse, without the value `serde_json` quotes in its own message.
pub fn json_failure(error: &serde_json::Error) -> String {
    format!(
        "{:?} error at line {} column {}",
        error.classify(),
        error.line(),
        error.column()
    )
}

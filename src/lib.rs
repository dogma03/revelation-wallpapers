use std::fmt::Write as _;
pub fn quote_json(value: &str) -> String {
    let mut s = String::from("\"");
    for c in value.chars() {
        match c {
            '"' => s.push_str("\\\""),
            '\\' => s.push_str("\\\\"),
            c if c < ' ' => {
                write!(s, "\\u{:04x}", c as u32).unwrap();
            }
            _ => s.push(c),
        }
    }
    s.push('"');
    s
}

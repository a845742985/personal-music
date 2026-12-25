//! `pm-audio` command-line entry point. See README.md for commands.

use pm_audio::app;
use pm_audio::cli::{HELP, parse_args};

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let code = match parse_args(&args) {
        Ok(cli) => app::run(cli),
        Err(message) => {
            eprintln!("error: {message}\n\n{HELP}");
            2
        }
    };
    std::process::exit(code);
}

use std::path::Path;
use std::process::ExitCode;

use gaokun_touchscreen_tuner::{SYSFS_SPI_DEVICES, apply_batch, parse_helper_args};

fn run() -> Result<(), String> {
    let arguments: Vec<String> = std::env::args().skip(1).collect();
    let request = parse_helper_args(&arguments)?;
    let assignments: Vec<&str> = request.assignments.iter().map(String::as_str).collect();

    let applied = apply_batch(Path::new(SYSFS_SPI_DEVICES), &request.device, &assignments)
        .map_err(|error| error.to_string())?;

    for assignment in applied {
        println!("已写入{}={}。", assignment.parameter.name, assignment.value);
    }
    Ok(())
}

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(error) => {
            eprintln!("错误：{error}");
            ExitCode::FAILURE
        }
    }
}

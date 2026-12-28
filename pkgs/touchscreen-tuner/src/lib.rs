use std::collections::HashSet;
use std::fmt;
use std::fs::{self, OpenOptions};
use std::io::Write;
use std::path::{Path, PathBuf};

pub const SYSFS_SPI_DEVICES: &str = "/sys/bus/spi/devices";

const U8_MAX: i64 = u8::MAX as i64;
const U16_MAX: i64 = u16::MAX as i64;
const S16_MIN: i64 = i16::MIN as i64;
const S16_MAX: i64 = i16::MAX as i64;
const S32_MIN: i64 = i32::MIN as i64;
const S32_MAX: i64 = i32::MAX as i64;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ParameterKind {
    Bool,
    U8,
    U16,
    S16,
    S32,
}

impl ParameterKind {
    pub const fn label(self) -> &'static str {
        match self {
            Self::Bool => "bool",
            Self::U8 => "u8",
            Self::U16 => "u16",
            Self::S16 => "s16",
            Self::S32 => "s32",
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Parameter {
    pub name: &'static str,
    pub group: &'static str,
    pub kind: ParameterKind,
    pub min: i64,
    pub max: i64,
}

impl Parameter {
    const fn boolean(name: &'static str, group: &'static str) -> Self {
        Self {
            name,
            group,
            kind: ParameterKind::Bool,
            min: 0,
            max: 1,
        }
    }

    const fn u8(name: &'static str, group: &'static str, max: i64) -> Self {
        Self {
            name,
            group,
            kind: ParameterKind::U8,
            min: 0,
            max,
        }
    }

    const fn u16(name: &'static str, group: &'static str) -> Self {
        Self {
            name,
            group,
            kind: ParameterKind::U16,
            min: 0,
            max: U16_MAX,
        }
    }

    const fn s16(name: &'static str, group: &'static str) -> Self {
        Self {
            name,
            group,
            kind: ParameterKind::S16,
            min: S16_MIN,
            max: S16_MAX,
        }
    }

    const fn s32(name: &'static str, group: &'static str) -> Self {
        Self {
            name,
            group,
            kind: ParameterKind::S32,
            min: S32_MIN,
            max: S32_MAX,
        }
    }
}

macro_rules! boolean {
    ($name:literal, $group:literal) => {
        Parameter::boolean($name, $group)
    };
}

macro_rules! u8_max {
    ($name:literal, $group:literal, $max:literal) => {
        Parameter::u8($name, $group, $max)
    };
}

macro_rules! u8_full {
    ($name:literal, $group:literal) => {
        Parameter::u8($name, $group, U8_MAX)
    };
}

macro_rules! u16_full {
    ($name:literal, $group:literal) => {
        Parameter::u16($name, $group)
    };
}

macro_rules! s16_full {
    ($name:literal, $group:literal) => {
        Parameter::s16($name, $group)
    };
}

macro_rules! s32_full {
    ($name:literal, $group:literal) => {
        Parameter::s32($name, $group)
    };
}

pub const PARAMETERS: &[Parameter] = &[
    u8_max!("baseline_mode", "基线", 2),
    boolean!("baseline_fw_finger", "基线"),
    s16_full!("baseline_gate", "基线"),
    boolean!("cmf_enabled", "共模滤波"),
    u8_max!("cmf_mode", "共模滤波", 3),
    s16_full!("cmf_exclusion", "共模滤波"),
    s16_full!("cmf_max_correction", "共模滤波"),
    boolean!("iir_enabled", "时间滤波"),
    u16_full!("iir_decay_weight", "时间滤波"),
    u16_full!("iir_decay_step", "时间滤波"),
    s16_full!("iir_noise_floor", "时间滤波"),
    s16_full!("iir_gate_floor", "时间滤波"),
    u8_full!("iir_gate_ratio_q8", "时间滤波"),
    s16_full!("macro_threshold", "检测"),
    s16_full!("peak_threshold", "检测"),
    s16_full!("peak_edge_threshold", "检测"),
    s16_full!("peak_drift_limit", "检测"),
    u8_max!("peak_merge_radius", "检测", 5),
    u8_full!("min_area", "检测"),
    u16_full!("iso_nbr_ratio_q8", "检测"),
    u8_full!("edge_min_area", "检测"),
    boolean!("palm_enabled", "手掌"),
    boolean!("palm_zone_scan", "手掌"),
    u16_full!("palm_contact_area", "手掌"),
    u8_full!("palm_area_threshold", "手掌"),
    s32_full!("palm_signal_threshold", "手掌"),
    s16_full!("palm_density_low", "手掌"),
    boolean!("hand_enabled", "手掌区域"),
    u8_max!("hand_margin", "手掌区域", 8),
    u8_max!("hand_hold_frames", "手掌区域", 120),
    u8_max!("hand_land_frames", "手掌区域", 60),
    u8_max!("hand_land_dist", "手掌区域", 60),
    boolean!("pressure_enabled", "输出"),
    boolean!("edge_comp_enabled", "边缘补偿"),
    s16_full!("edge_boost_pct", "边缘补偿"),
    s16_full!("edge_push_q8", "边缘补偿"),
    s16_full!("edge_blend_q8", "边缘补偿"),
    u8_max!("edge_comp_mode", "边缘补偿", 1),
    u8_max!("edge_peak_mode", "边缘补偿", 1),
    boolean!("zone_split", "边缘补偿"),
    s32_full!("track_dist2_max", "跟踪"),
    u8_full!("track_lost_frames", "跟踪"),
    u8_full!("track_fw_lost_frames", "跟踪"),
    u8_full!("debounce_base", "跟踪"),
    boolean!("ghost_row_filter", "跟踪"),
    s32_full!("debounce_strong", "跟踪"),
    s32_full!("track_min_signal", "跟踪"),
    boolean!("track_smoothing", "跟踪"),
    boolean!("track_active_guard", "跟踪"),
    u8_full!("track_start_debounce", "跟踪"),
    s32_full!("track_jump_dist2", "跟踪"),
    s32_full!("track_tap_radius", "快速点击"),
    s32_full!("track_tap_speed", "快速点击"),
    s32_full!("track_tap_hard", "快速点击"),
    s32_full!("track_tap_fall", "快速点击"),
    s32_full!("track_tap_floor", "快速点击"),
    boolean!("track_tap_snap", "快速点击"),
    s32_full!("track_filter_mincutoff", "坐标滤波"),
    s32_full!("track_filter_beta", "坐标滤波"),
    s32_full!("track_filter_dcutoff", "坐标滤波"),
    s32_full!("idle_ms", "控制器"),
];

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ValidationError {
    EmptyValue {
        name: String,
    },
    UnknownParameter {
        name: String,
    },
    MalformedAssignment {
        assignment: String,
    },
    DuplicateParameter {
        name: String,
    },
    InvalidInteger {
        name: String,
        value: String,
    },
    OutOfRange {
        name: String,
        value: i64,
        min: i64,
        max: i64,
    },
}

impl fmt::Display for ValidationError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::EmptyValue { name } => write!(formatter, "参数{name}的值为空"),
            Self::UnknownParameter { name } => write!(formatter, "未知参数：{name}"),
            Self::MalformedAssignment { assignment } => {
                write!(formatter, "参数赋值格式无效：{assignment}")
            }
            Self::DuplicateParameter { name } => write!(formatter, "参数重复：{name}"),
            Self::InvalidInteger { name, value } => {
                write!(formatter, "参数{name}的值不是十进制整数：{value}")
            }
            Self::OutOfRange {
                name,
                value,
                min,
                max,
            } => write!(formatter, "参数{name}的值{value}超出范围{min}..={max}"),
        }
    }
}

impl std::error::Error for ValidationError {}

#[derive(Debug)]
pub enum ApplyError {
    InvalidDevice(String),
    Validation(ValidationError),
    Write {
        name: &'static str,
        source: std::io::Error,
    },
}

impl fmt::Display for ApplyError {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::InvalidDevice(message) => write!(formatter, "设备目录无效：{message}"),
            Self::Validation(error) => error.fmt(formatter),
            Self::Write { name, source } => write!(formatter, "写入参数{name}失败：{source}"),
        }
    }
}

impl std::error::Error for ApplyError {}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ValidatedAssignment {
    pub parameter: &'static Parameter,
    pub value: i64,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HelperRequest {
    pub device: String,
    pub assignments: Vec<String>,
}

pub fn parameter_by_name(name: &str) -> Option<&'static Parameter> {
    PARAMETERS.iter().find(|parameter| parameter.name == name)
}

fn parse_decimal(text: &str) -> Option<i64> {
    let digits = text.strip_prefix('-').unwrap_or(text);
    if digits.is_empty() || !digits.bytes().all(|byte| byte.is_ascii_digit()) {
        return None;
    }
    text.parse::<i64>().ok()
}

pub fn validate_value(parameter: &Parameter, text: &str) -> Result<i64, ValidationError> {
    if text.is_empty() {
        return Err(ValidationError::EmptyValue {
            name: parameter.name.to_owned(),
        });
    }

    let value = parse_decimal(text).ok_or_else(|| ValidationError::InvalidInteger {
        name: parameter.name.to_owned(),
        value: text.to_owned(),
    })?;

    if value < parameter.min || value > parameter.max {
        return Err(ValidationError::OutOfRange {
            name: parameter.name.to_owned(),
            value,
            min: parameter.min,
            max: parameter.max,
        });
    }
    Ok(value)
}

pub fn validate_assignments(
    assignments: &[&str],
) -> Result<Vec<ValidatedAssignment>, ValidationError> {
    let mut seen = HashSet::new();
    let mut validated = Vec::with_capacity(assignments.len());

    for assignment in assignments {
        let (name, value) =
            assignment
                .split_once('=')
                .ok_or_else(|| ValidationError::MalformedAssignment {
                    assignment: (*assignment).to_owned(),
                })?;
        let parameter =
            parameter_by_name(name).ok_or_else(|| ValidationError::UnknownParameter {
                name: name.to_owned(),
            })?;
        if !seen.insert(parameter.name) {
            return Err(ValidationError::DuplicateParameter {
                name: parameter.name.to_owned(),
            });
        }
        let value = validate_value(parameter, value)?;
        validated.push(ValidatedAssignment { parameter, value });
    }

    Ok(validated)
}

pub fn parse_helper_args(arguments: &[String]) -> Result<HelperRequest, String> {
    if arguments.len() < 4 {
        return Err(
            "用法：gaokun-touchscreen-helper --device <algo目录> set NAME=VALUE ...".to_owned(),
        );
    }
    if arguments[0] != "--device" {
        return Err("第一个参数必须为--device".to_owned());
    }
    if arguments[1].is_empty() {
        return Err("--device的值不能为空".to_owned());
    }
    if arguments[2] != "set" {
        return Err("第二个子命令必须为set".to_owned());
    }
    if arguments[3..].iter().any(String::is_empty) {
        return Err("参数赋值不能为空".to_owned());
    }

    Ok(HelperRequest {
        device: arguments[1].clone(),
        assignments: arguments[3..].to_vec(),
    })
}

fn is_valid_algo_dir(path: &Path) -> bool {
    path.is_dir() && path.join("peak_threshold").is_file()
}

pub fn discover_devices() -> std::io::Result<Vec<PathBuf>> {
    discover_devices_in(Path::new(SYSFS_SPI_DEVICES))
}

pub fn discover_devices_in(spi_devices: &Path) -> std::io::Result<Vec<PathBuf>> {
    let entries = match fs::read_dir(spi_devices) {
        Ok(entries) => entries,
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => return Ok(Vec::new()),
        Err(error) => return Err(error),
    };

    let mut devices = Vec::new();
    for entry in entries.flatten() {
        let candidate = entry.path().join("algo");
        if !is_valid_algo_dir(&candidate) {
            continue;
        }
        if let Ok(canonical) = candidate.canonicalize() {
            if !devices.contains(&canonical) {
                devices.push(canonical);
            }
        }
    }
    devices.sort();
    Ok(devices)
}

pub fn validate_device_in(spi_devices: &Path, device: &str) -> Result<PathBuf, String> {
    let canonical = Path::new(device)
        .canonicalize()
        .map_err(|error| format!("无法解析{device}：{error}"))?;
    let devices = discover_devices_in(spi_devices)
        .map_err(|error| format!("无法扫描{}：{error}", spi_devices.display()))?;
    if devices.iter().any(|candidate| candidate == &canonical) {
        Ok(canonical)
    } else {
        Err(format!("{device}不是当前SPI设备暴露的algo目录"))
    }
}

pub fn read_parameter(device: &Path, parameter: &Parameter) -> std::io::Result<i64> {
    let text = fs::read_to_string(device.join(parameter.name))?;
    validate_value(parameter, text.trim())
        .map_err(|error| std::io::Error::new(std::io::ErrorKind::InvalidData, error.to_string()))
}

fn write_parameter(device: &Path, assignment: ValidatedAssignment) -> Result<(), ApplyError> {
    let mut file = OpenOptions::new()
        .write(true)
        .open(device.join(assignment.parameter.name))
        .map_err(|source| ApplyError::Write {
            name: assignment.parameter.name,
            source,
        })?;
    writeln!(file, "{}", assignment.value).map_err(|source| ApplyError::Write {
        name: assignment.parameter.name,
        source,
    })
}

pub fn apply_batch(
    spi_devices: &Path,
    device: &str,
    assignments: &[&str],
) -> Result<Vec<ValidatedAssignment>, ApplyError> {
    let device = validate_device_in(spi_devices, device).map_err(ApplyError::InvalidDevice)?;

    // 所有参数必须先完成白名单、整数类型、范围和重复检查，之后才允许写入。
    let validated = validate_assignments(assignments).map_err(ApplyError::Validation)?;

    for assignment in &validated {
        write_parameter(&device, *assignment)?;
    }
    Ok(validated)
}

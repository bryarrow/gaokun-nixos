use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};

use gaokun_touchscreen_tuner::{
    ApplyError, PARAMETERS, ValidationError, apply_batch, discover_devices_in, parameter_by_name,
    parse_helper_args, validate_assignments, validate_device_in, validate_value,
};

static NEXT_TREE: AtomicU64 = AtomicU64::new(0);

struct TempTree {
    path: PathBuf,
}

impl TempTree {
    fn new() -> Self {
        let id = NEXT_TREE.fetch_add(1, Ordering::Relaxed);
        let path = std::env::temp_dir().join(format!(
            "gaokun-touchscreen-tuner-test-{}-{id}",
            std::process::id()
        ));
        if path.exists() {
            fs::remove_dir_all(&path).expect("清理旧测试目录");
        }
        fs::create_dir_all(&path).expect("创建测试目录");
        Self { path }
    }

    fn make_device(&self, name: &str) -> PathBuf {
        let algo = self.path.join(name).join("algo");
        fs::create_dir_all(&algo).expect("创建设备目录");
        fs::write(algo.join("peak_threshold"), "280\n").expect("写测试参数");
        fs::write(algo.join("stats"), "frames 10\n").expect("写测试统计");
        fs::write(algo.join("coord_scale"), "1\n").expect("写测试缩放");
        algo
    }
}

impl Drop for TempTree {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.path);
    }
}

#[test]
fn parameter_names_are_unique() {
    let mut names = std::collections::HashSet::new();
    for parameter in PARAMETERS {
        assert!(names.insert(parameter.name), "重复参数：{}", parameter.name);
        assert!(parameter.min <= parameter.max);
    }
    assert_eq!(PARAMETERS.len(), 61);
}

#[test]
fn validates_types_and_ranges() {
    let baseline_mode = parameter_by_name("baseline_mode").unwrap();
    assert_eq!(validate_value(baseline_mode, "2").unwrap(), 2);
    assert!(matches!(
        validate_value(baseline_mode, "3"),
        Err(ValidationError::OutOfRange { .. })
    ));
    assert!(matches!(
        validate_value(baseline_mode, "-1"),
        Err(ValidationError::OutOfRange { .. })
    ));

    let enabled = parameter_by_name("cmf_enabled").unwrap();
    assert_eq!(validate_value(enabled, "1").unwrap(), 1);
    assert!(matches!(
        validate_value(enabled, "true"),
        Err(ValidationError::InvalidInteger { .. })
    ));

    let gate = parameter_by_name("baseline_gate").unwrap();
    assert_eq!(validate_value(gate, "-32768").unwrap(), i64::from(i16::MIN));
    assert!(matches!(
        validate_value(gate, "32768"),
        Err(ValidationError::OutOfRange { .. })
    ));
}

#[test]
fn rejects_unknown_malformed_and_duplicate_assignments() {
    assert!(matches!(
        validate_assignments(&["unknown=1"]),
        Err(ValidationError::UnknownParameter { .. })
    ));
    assert!(matches!(
        validate_assignments(&["baseline_mode"]),
        Err(ValidationError::MalformedAssignment { .. })
    ));
    assert!(matches!(
        validate_assignments(&["baseline_mode=1", "baseline_mode=2"]),
        Err(ValidationError::DuplicateParameter { .. })
    ));
}

#[test]
fn parses_only_the_documented_helper_command() {
    let arguments = vec![
        "--device".to_owned(),
        "/sys/devices/platform/spi0.0/algo".to_owned(),
        "set".to_owned(),
        "baseline_mode=1".to_owned(),
    ];
    let request = parse_helper_args(&arguments).unwrap();
    assert_eq!(request.device, "/sys/devices/platform/spi0.0/algo");
    assert_eq!(request.assignments, ["baseline_mode=1"]);

    let mut wrong_command = arguments;
    wrong_command[2] = "get".to_owned();
    assert!(parse_helper_args(&wrong_command).is_err());
    assert!(parse_helper_args(&["--device".to_owned()]).is_err());
}

#[test]
fn discovers_algo_directories_with_the_required_interface() {
    let tree = TempTree::new();
    let valid = tree.make_device("spi0.0");
    let incomplete = tree.path.join("spi0.1").join("algo");
    fs::create_dir_all(&incomplete).unwrap();
    fs::write(incomplete.join("stats"), "frames 10\n").unwrap();

    let devices = discover_devices_in(&tree.path).unwrap();
    assert_eq!(devices, vec![valid.canonicalize().unwrap()]);
}

#[test]
fn rejects_a_device_outside_the_spi_scan() {
    let tree = TempTree::new();
    tree.make_device("spi0.0");
    let foreign_tree = TempTree::new();
    let foreign = foreign_tree.make_device("spi9.9");

    assert!(validate_device_in(&tree.path, foreign.to_str().unwrap()).is_err());
}

#[test]
fn validates_the_whole_batch_before_the_first_write() {
    let tree = TempTree::new();
    let device = tree.make_device("spi0.0");
    fs::write(device.join("baseline_gate"), "20\n").unwrap();

    let result = apply_batch(
        &tree.path,
        device.to_str().unwrap(),
        &["baseline_gate=30", "baseline_mode=99"],
    );

    assert!(matches!(result, Err(ApplyError::Validation(_))));
    assert_eq!(
        fs::read_to_string(device.join("baseline_gate")).unwrap(),
        "20\n"
    );
}

#[test]
fn writes_only_validated_assignments_as_decimal_text() {
    let tree = TempTree::new();
    let device = tree.make_device("spi0.0");
    fs::write(device.join("baseline_mode"), "0\n").unwrap();
    fs::write(device.join("baseline_gate"), "20\n").unwrap();
    fs::write(device.join("unknown_private_file"), "unchanged\n").unwrap();

    let applied = apply_batch(
        &tree.path,
        device.to_str().unwrap(),
        &["baseline_mode=1", "baseline_gate=42"],
    )
    .unwrap();

    assert_eq!(applied.len(), 2);
    assert_eq!(
        fs::read_to_string(device.join("baseline_mode")).unwrap(),
        "1\n"
    );
    assert_eq!(
        fs::read_to_string(device.join("baseline_gate")).unwrap(),
        "42\n"
    );
    assert_eq!(
        fs::read_to_string(device.join("unknown_private_file")).unwrap(),
        "unchanged\n"
    );
}

#[test]
fn duplicate_batch_does_not_modify_any_file() {
    let tree = TempTree::new();
    let device = tree.make_device("spi0.0");
    fs::write(device.join("baseline_mode"), "0\n").unwrap();

    let result = apply_batch(
        &tree.path,
        device.to_str().unwrap(),
        &["baseline_mode=1", "baseline_mode=2"],
    );

    assert!(matches!(result, Err(ApplyError::Validation(_))));
    assert_eq!(
        fs::read_to_string(device.join("baseline_mode")).unwrap(),
        "0\n"
    );
}

#[test]
fn accepts_the_canonical_discovered_path() {
    let tree = TempTree::new();
    let device = tree.make_device("spi0.0").canonicalize().unwrap();
    assert_eq!(
        validate_device_in(&tree.path, device.to_str().unwrap()).unwrap(),
        device
    );
    assert!(Path::new(&device).is_absolute());
}

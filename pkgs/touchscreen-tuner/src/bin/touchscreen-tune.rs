use std::cell::RefCell;
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::rc::Rc;

use gaokun_touchscreen_tuner::{
    PARAMETERS, Parameter, discover_devices, read_parameter, validate_value,
};
use gtk::prelude::*;
use gtk::{
    Application, ApplicationWindow, Box as GtkBox, Button, ComboBoxText, Expander, Frame, Label,
    Orientation, PolicyType, ScrolledWindow, SpinButton, Switch,
};
use gtk4 as gtk;

const FALLBACK_PKEXEC: &str = "/usr/bin/pkexec";

#[derive(Clone)]
enum Control {
    Switch(Switch),
    Spin(SpinButton),
}

impl Control {
    fn value(&self) -> i64 {
        match self {
            Self::Switch(widget) => i64::from(widget.is_active()),
            Self::Spin(widget) => i64::from(widget.value_as_int()),
        }
    }
}

struct UiState {
    refreshing: bool,
    current_device: Option<PathBuf>,
    originals: HashMap<&'static str, i64>,
    controls: HashMap<&'static str, Control>,
}

impl UiState {
    fn new() -> Self {
        Self {
            refreshing: false,
            current_device: None,
            originals: HashMap::new(),
            controls: HashMap::new(),
        }
    }
}

fn clear_form(form: &GtkBox) {
    while let Some(child) = form.first_child() {
        form.remove(&child);
    }
}

fn make_group(form: &GtkBox, group: &str) -> GtkBox {
    let wrapper = GtkBox::new(Orientation::Vertical, 6);

    let title = Label::new(Some(group));
    title.set_xalign(0.0);
    title.set_margin_top(8);
    title.add_css_class("heading");
    wrapper.append(&title);

    let frame = Frame::new(None);
    let rows = GtkBox::new(Orientation::Vertical, 8);
    rows.set_margin_top(8);
    rows.set_margin_bottom(8);
    rows.set_margin_start(10);
    rows.set_margin_end(10);
    frame.set_child(Some(&rows));
    wrapper.append(&frame);
    form.append(&wrapper);
    rows
}

fn parameter_row(parameter: &Parameter, value: i64) -> (GtkBox, Control) {
    let row = GtkBox::new(Orientation::Horizontal, 12);

    let name = Label::new(Some(parameter.name));
    name.set_xalign(0.0);
    name.set_hexpand(true);
    name.set_tooltip_text(Some(&format!(
        "{}，范围{}..={}",
        parameter.kind.label(),
        parameter.min,
        parameter.max
    )));
    row.append(&name);

    let control = match parameter.kind {
        gaokun_touchscreen_tuner::ParameterKind::Bool => {
            let widget = Switch::new();
            widget.set_active(value != 0);
            widget.set_halign(gtk::Align::End);
            row.append(&widget);
            Control::Switch(widget)
        }
        _ => {
            let adjustment = gtk::Adjustment::new(
                value as f64,
                parameter.min as f64,
                parameter.max as f64,
                1.0,
                10.0,
                0.0,
            );
            let widget = SpinButton::new(Some(&adjustment), 1.0, 0);
            widget.set_numeric(true);
            widget.set_width_chars(14);
            widget.set_max_width_chars(14);
            widget.set_halign(gtk::Align::End);
            row.append(&widget);
            Control::Spin(widget)
        }
    };

    (row, control)
}

fn load_device(
    device: PathBuf,
    state: &Rc<RefCell<UiState>>,
    form: &GtkBox,
    status: &Label,
    diagnostics: &Label,
) {
    clear_form(form);

    let mut controls = HashMap::new();
    let mut originals = HashMap::new();
    let mut loaded = 0usize;
    let mut failed = 0usize;
    let mut current_group = "";
    let mut group_box: Option<GtkBox> = None;

    for parameter in PARAMETERS {
        if parameter.group != current_group {
            current_group = parameter.group;
            group_box = Some(make_group(form, current_group));
        }
        let rows = group_box.as_ref().expect("参数分组已创建");

        match read_parameter(&device, parameter) {
            Ok(value) => {
                let (row, control) = parameter_row(parameter, value);
                rows.append(&row);
                controls.insert(parameter.name, control);
                originals.insert(parameter.name, value);
                loaded += 1;
            }
            Err(_) => {
                failed += 1;
                let row = GtkBox::new(Orientation::Horizontal, 12);
                let name = Label::new(Some(parameter.name));
                name.set_xalign(0.0);
                name.set_hexpand(true);
                row.append(&name);
                let error = Label::new(Some("无法读取"));
                error.add_css_class("error");
                row.append(&error);
                rows.append(&row);
            }
        }
    }

    let coord_scale = fs::read_to_string(device.join("coord_scale"))
        .map(|value| value.trim().to_owned())
        .unwrap_or_else(|_| "无法读取".to_owned());
    let stats = fs::read_to_string(device.join("stats"))
        .unwrap_or_else(|error| format!("无法读取stats：{error}\n"));

    let mut state = state.borrow_mut();
    state.current_device = Some(device.clone());
    state.controls = controls;
    state.originals = originals;

    let failure_text = if failed == 0 {
        String::new()
    } else {
        format!("；{failed}个参数读取失败")
    };
    status.set_text(&format!(
        "已读取{loaded}个参数，coord_scale={coord_scale}{failure_text}。设备：{}",
        device.display()
    ));
    diagnostics.set_text(&stats);
}

fn refresh_devices(
    state: &Rc<RefCell<UiState>>,
    combo: &ComboBoxText,
    form: &GtkBox,
    status: &Label,
    diagnostics: &Label,
) {
    let devices = match discover_devices() {
        Ok(devices) => devices,
        Err(error) => {
            status.set_text(&format!("错误：无法扫描SPI设备：{error}"));
            return;
        }
    };

    let previous = state.borrow().current_device.clone();
    {
        let mut state = state.borrow_mut();
        state.refreshing = true;
        state.current_device = None;
        state.controls.clear();
        state.originals.clear();
    }
    combo.remove_all();

    for device in &devices {
        let display = device.to_string_lossy();
        combo.append(Some(&display), &display);
    }

    let active = previous
        .as_ref()
        .and_then(|path| devices.iter().position(|candidate| candidate == path))
        .unwrap_or(0);
    if !devices.is_empty() {
        combo.set_active(Some(active as u32));
    }
    state.borrow_mut().refreshing = false;

    if let Some(device) = devices.get(active) {
        load_device(device.clone(), state, form, status, diagnostics);
    } else {
        clear_form(form);
        status.set_text("未找到HX83121A的algo参数组。请确认驱动已加载后刷新。");
        diagnostics.set_text("未获取到stats。");
    }
}

fn collect_changes(state: &Rc<RefCell<UiState>>) -> Result<Option<(PathBuf, Vec<String>)>, String> {
    let state = state.borrow();
    let Some(device) = state.current_device.clone() else {
        return Err("尚未找到可用的触控设备".to_owned());
    };

    let mut changes = Vec::new();
    for parameter in PARAMETERS {
        let Some(control) = state.controls.get(parameter.name) else {
            continue;
        };
        let Some(original) = state.originals.get(parameter.name) else {
            continue;
        };

        let value = control.value();
        validate_value(parameter, &value.to_string()).map_err(|error| error.to_string())?;
        if value != *original {
            changes.push(format!("{}={}", parameter.name, value));
        }
    }

    if changes.is_empty() {
        Ok(None)
    } else {
        Ok(Some((device, changes)))
    }
}

fn helper_path() -> Result<PathBuf, String> {
    let executable =
        std::env::current_exe().map_err(|error| format!("无法确定当前程序路径：{error}"))?;
    let directory = executable
        .parent()
        .ok_or_else(|| "当前程序路径没有父目录".to_owned())?;
    let helper = directory.join("gaokun-touchscreen-helper");
    if helper.is_file() {
        Ok(helper)
    } else {
        Err(format!("未找到提权helper：{}", helper.display()))
    }
}

fn apply_changes(state: &Rc<RefCell<UiState>>, form: &GtkBox, status: &Label, diagnostics: &Label) {
    let (device, changes) = match collect_changes(state) {
        Ok(Some(changes)) => changes,
        Ok(None) => {
            status.set_text("没有待应用的修改。");
            return;
        }
        Err(error) => {
            status.set_text(&format!("错误：{error}"));
            return;
        }
    };

    let helper = match helper_path() {
        Ok(path) => path,
        Err(error) => {
            status.set_text(&format!("错误：{error}"));
            return;
        }
    };
    let pkexec = option_env!("PKEXEC_PATH").unwrap_or(FALLBACK_PKEXEC);
    if !Path::new(pkexec).is_absolute() {
        status.set_text("错误：pkexec路径不是绝对路径。");
        return;
    }

    let output = Command::new(pkexec)
        .env_clear()
        .current_dir("/")
        .arg(&helper)
        .arg("--device")
        .arg(&device)
        .arg("set")
        .args(&changes)
        .output();

    match output {
        Ok(output) if output.status.success() => {
            load_device(device, state, form, status, diagnostics);
            status.set_text(&format!("已应用{}项修改并重新读取。", changes.len()));
        }
        Ok(output) => {
            let detail = String::from_utf8_lossy(&output.stderr).trim().to_owned();
            if detail.is_empty() {
                status.set_text("错误：提权写入失败，草稿已保留。");
            } else {
                status.set_text(&format!("错误：提权写入失败，草稿已保留。{detail}"));
            }
        }
        Err(error) => status.set_text(&format!("错误：无法启动pkexec：{error}")),
    }
}

fn build_ui(application: &Application) {
    let window = ApplicationWindow::builder()
        .application(application)
        .title("触摸屏调参")
        .default_width(980)
        .default_height(760)
        .build();

    let root = GtkBox::new(Orientation::Vertical, 10);
    root.set_margin_top(12);
    root.set_margin_bottom(12);
    root.set_margin_start(12);
    root.set_margin_end(12);

    let toolbar = GtkBox::new(Orientation::Horizontal, 8);
    let device_label = Label::new(Some("设备"));
    toolbar.append(&device_label);
    let device_combo = ComboBoxText::new();
    device_combo.set_hexpand(true);
    toolbar.append(&device_combo);

    let refresh_button = Button::with_label("刷新");
    let discard_button = Button::with_label("放弃修改");
    let apply_button = Button::with_label("应用修改");
    toolbar.append(&refresh_button);
    toolbar.append(&discard_button);
    toolbar.append(&apply_button);
    root.append(&toolbar);

    let status = Label::new(Some("正在查找触控设备…"));
    status.set_xalign(0.0);
    status.set_wrap(true);
    status.set_selectable(true);
    root.append(&status);

    let scrolled = ScrolledWindow::new();
    scrolled.set_policy(PolicyType::Never, PolicyType::Automatic);
    scrolled.set_vexpand(true);
    let form = GtkBox::new(Orientation::Vertical, 10);
    scrolled.set_child(Some(&form));
    root.append(&scrolled);

    let diagnostic_text = Label::new(Some("尚未读取统计数据。"));
    diagnostic_text.set_xalign(0.0);
    diagnostic_text.set_wrap(true);
    diagnostic_text.set_selectable(true);
    let diagnostics = Expander::new(Some("诊断信息"));
    diagnostics.set_child(Some(&diagnostic_text));
    root.append(&diagnostics);

    window.set_child(Some(&root));

    let state = Rc::new(RefCell::new(UiState::new()));

    {
        let state = Rc::clone(&state);
        let form = form.clone();
        let status = status.clone();
        let diagnostic_text = diagnostic_text.clone();
        device_combo.connect_changed(move |combo| {
            if state.borrow().refreshing {
                return;
            }
            let Some(identifier) = combo.active_id() else {
                return;
            };
            load_device(
                PathBuf::from(identifier.as_str()),
                &state,
                &form,
                &status,
                &diagnostic_text,
            );
        });
    }

    {
        let state = Rc::clone(&state);
        let combo = device_combo.clone();
        let form = form.clone();
        let status = status.clone();
        let diagnostic_text = diagnostic_text.clone();
        refresh_button.connect_clicked(move |_| {
            refresh_devices(&state, &combo, &form, &status, &diagnostic_text);
        });
    }

    {
        let state = Rc::clone(&state);
        let form = form.clone();
        let status = status.clone();
        let diagnostic_text = diagnostic_text.clone();
        discard_button.connect_clicked(move |_| {
            let device = state.borrow().current_device.clone();
            if let Some(device) = device {
                load_device(device, &state, &form, &status, &diagnostic_text);
                status.set_text("已放弃修改并重新读取当前值。");
            } else {
                status.set_text("尚无可重新读取的设备。");
            }
        });
    }

    {
        let state = Rc::clone(&state);
        let form = form.clone();
        let status = status.clone();
        let diagnostic_text = diagnostic_text.clone();
        apply_button.connect_clicked(move |_| {
            apply_changes(&state, &form, &status, &diagnostic_text);
        });
    }

    refresh_devices(&state, &device_combo, &form, &status, &diagnostic_text);
    window.present();
}

fn main() {
    let application = Application::builder()
        .application_id("org.gaokun3.TouchscreenTune")
        .build();
    application.connect_activate(build_ui);
    application.run();
}

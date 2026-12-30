use std::cell::RefCell;
use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::rc::Rc;
use std::sync::mpsc;
use std::thread;
use std::time::Duration;

use gaokun_touchscreen_tuner::{
    PARAMETER_GROUPS, PARAMETERS, Parameter, ParameterKind, discover_devices, mode_label,
    read_parameter, validate_value,
};
use gtk::prelude::*;
use gtk::{
    Align, Application, ApplicationWindow, Box as GtkBox, Button, CssProvider, DropDown, HeaderBar,
    Image, Label, ListBox, ListBoxRow, Orientation, PolicyType, ScrolledWindow, SearchEntry,
    SelectionMode, Separator, SpinButton, StringList, Switch,
};
use gtk4 as gtk;

const APP_ID: &str = "org.gaokun3.TouchscreenTune";
const ICON_NAME: &str = "touchscreen-tune";
const FALLBACK_PKEXEC: &str = "/usr/bin/pkexec";

const APP_CSS: &str = r#"
.subtitle-label {
  font-size: 0.85em;
  opacity: 0.72;
}

.context-bar {
  padding: 8px 14px;
  border-bottom: 1px solid alpha(currentColor, 0.12);
  background-color: alpha(currentColor, 0.025);
}

.hint-note {
  font-size: 0.86em;
  opacity: 0.72;
}

.status-banner {
  padding: 7px 14px;
  border-top: 1px solid alpha(currentColor, 0.12);
  font-size: 0.90em;
}

.status-info {
  background-color: alpha(@theme_selected_bg_color, 0.10);
}

.status-success {
  background-color: alpha(@success_color, 0.14);
}

.status-error {
  background-color: alpha(@error_color, 0.14);
}

.sidebar-pane {
  background-color: alpha(currentColor, 0.02);
}

.sidebar-section-label {
  font-size: 0.78em;
  font-weight: 700;
  opacity: 0.62;
  margin-top: 8px;
  margin-bottom: 2px;
  margin-start: 10px;
}

.sidebar-row {
  padding: 7px 10px;
  border-radius: 8px;
  margin: 1px 6px;
}

.sidebar-count {
  font-size: 0.82em;
  opacity: 0.62;
  padding: 1px 6px;
}

.dirty-pill {
  font-size: 0.78em;
  font-weight: 700;
  padding: 1px 7px;
  border-radius: 999px;
  background-color: @theme_selected_bg_color;
  color: @theme_selected_fg_color;
}

.scale-badge {
  font-size: 0.85em;
  font-weight: 600;
  padding: 3px 9px;
  border-radius: 999px;
  background-color: alpha(currentColor, 0.08);
}

.group-title {
  font-size: 1.25em;
  font-weight: 700;
}

.stage-pill {
  font-size: 0.78em;
  font-weight: 600;
  padding: 2px 8px;
  border-radius: 999px;
  background-color: alpha(currentColor, 0.08);
  opacity: 0.82;
}

.group-desc {
  font-size: 0.92em;
  opacity: 0.78;
}

.param-card {
  border-radius: 12px;
  border: 1px solid alpha(currentColor, 0.14);
  background-color: alpha(currentColor, 0.025);
}

.param-row {
  padding: 11px 14px;
}

.param-row-dirty {
  background-color: alpha(@theme_selected_bg_color, 0.08);
}

.param-title {
  font-weight: 600;
  font-size: 1.0em;
}

.param-key {
  font-family: monospace;
  font-size: 0.84em;
  padding: 1px 6px;
  border-radius: 6px;
  background-color: alpha(currentColor, 0.08);
}

.param-meta {
  font-size: 0.82em;
  opacity: 0.65;
}

.param-desc {
  font-size: 0.90em;
  opacity: 0.78;
}

.param-dirty-tag {
  font-size: 0.78em;
  font-weight: 600;
  padding: 1px 7px;
  border-radius: 999px;
  background-color: alpha(@theme_selected_bg_color, 0.22);
}

.mode-badge {
  font-size: 0.84em;
  font-weight: 600;
  padding: 3px 9px;
  border-radius: 8px;
  background-color: alpha(currentColor, 0.08);
}

.diag-pre {
  font-family: monospace;
  font-size: 0.88em;
  padding: 12px 14px;
  border-radius: 10px;
  background-color: alpha(currentColor, 0.04);
}

.empty-card {
  padding: 28px 24px;
  border-radius: 12px;
  border: 1px solid alpha(currentColor, 0.12);
  background-color: alpha(currentColor, 0.02);
}

.search-banner {
  padding: 8px 12px;
  border-radius: 10px;
  background-color: alpha(@theme_selected_bg_color, 0.10);
}
"#;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum StatusTone {
    Info,
    Success,
    Error,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum NavTarget {
    All,
    Modified,
    Diagnostics,
    Group(&'static str),
}

#[derive(Clone)]
enum Control {
    Switch(Switch),
    Spin(SpinButton),
}

impl Control {
    fn value(&self) -> i64 {
        match self {
            Self::Switch(widget) => i64::from(widget.is_active()),
            Self::Spin(widget) => {
                widget.update();
                i64::from(widget.value_as_int())
            }
        }
    }

    fn set_value(&self, value: i64) {
        match self {
            Self::Switch(widget) => widget.set_active(value != 0),
            Self::Spin(widget) => widget.set_value(value as f64),
        }
    }
}

#[derive(Clone)]
struct ParameterRowWidgets {
    parameter: &'static Parameter,
    container: GtkBox,
    separator: Option<Separator>,
    control: Option<Control>,
    dirty_tag: Label,
    mode_badge: Option<Label>,
    reset_button: Option<Button>,
}

#[derive(Clone)]
struct GroupSectionWidgets {
    group_name: &'static str,
    wrapper: GtkBox,
    rows: Vec<ParameterRowWidgets>,
}

#[derive(Clone)]
struct SidebarGroupRow {
    group_name: &'static str,
    dirty_pill: Label,
}

#[derive(Clone)]
struct UiWidgets {
    subtitle: Label,
    device_dropdown: DropDown,
    scale_badge: Label,
    defaults_button: Button,
    refresh_button: Button,
    discard_button: Button,
    apply_button: Button,
    status_box: GtkBox,
    status_label: Label,
    search_entry: SearchEntry,
    search_banner: GtkBox,
    search_summary: Label,
    sidebar_list: ListBox,
    modified_nav_pill: Label,
    sidebar_groups: Vec<SidebarGroupRow>,
    groups_container: GtkBox,
    diagnostics_box: GtkBox,
    diag_device_label: Label,
    diag_scale_label: Label,
    diag_stats_label: Label,
    diag_contacts_label: Label,
    empty_box: GtkBox,
    empty_title: Label,
    empty_detail: Label,
}

struct UiState {
    refreshing: bool,
    applying: bool,
    devices: Vec<PathBuf>,
    current_device: Option<PathBuf>,
    coord_scale: Option<u8>,
    nav_target: NavTarget,
    search_query: String,
    originals: HashMap<&'static str, i64>,
    controls: HashMap<&'static str, Control>,
    sections: Vec<GroupSectionWidgets>,
    nav_rows: Vec<(ListBoxRow, NavTarget)>,
}

impl UiState {
    fn new() -> Self {
        Self {
            refreshing: false,
            applying: false,
            devices: Vec::new(),
            current_device: None,
            coord_scale: None,
            nav_target: PARAMETER_GROUPS
                .first()
                .map(|group| NavTarget::Group(group.name))
                .unwrap_or(NavTarget::All),
            search_query: String::new(),
            originals: HashMap::new(),
            controls: HashMap::new(),
            sections: Vec::new(),
            nav_rows: Vec::new(),
        }
    }
}

fn configure_theme_and_icons() {
    gtk::Window::set_default_icon_name(ICON_NAME);

    let Some(display) = gtk::gdk::Display::default() else {
        return;
    };

    let provider = CssProvider::new();
    provider.load_from_data(APP_CSS);
    gtk::style_context_add_provider_for_display(
        &display,
        &provider,
        gtk::STYLE_PROVIDER_PRIORITY_APPLICATION,
    );

    // 直接从./result或nix run启动时，把包内share/icons加入图标搜索路径，
    // 确保窗口与标题栏图标在未写入系统profile时也能正常加载。
    if let Ok(exe) = std::env::current_exe() {
        if let Some(icons_dir) = exe
            .parent()
            .and_then(Path::parent)
            .map(|prefix| prefix.join("share/icons"))
        {
            if icons_dir.is_dir() {
                let theme = gtk::IconTheme::for_display(&display);
                theme.add_search_path(&icons_dir);
            }
        }
    }
}

fn friendly_device_name(device: &Path) -> String {
    device
        .parent()
        .and_then(Path::file_name)
        .map(|name| name.to_string_lossy().into_owned())
        .unwrap_or_else(|| device.display().to_string())
}

fn format_coord_scale_badge(raw: Option<&str>) -> String {
    match raw {
        Some("10") => "缩放 10x (0.1 px)".to_owned(),
        Some("1") => "缩放 1x (1 px)".to_owned(),
        Some(other) => format!("缩放 {other}"),
        None => "缩放：无法读取".to_owned(),
    }
}

fn format_coord_scale_detail(raw: Option<&str>) -> String {
    match raw {
        Some("10") => "10（0.1 px 亚像素输出坐标，25600 × 16000）".to_owned(),
        Some("1") => "1（1 px 整数输出坐标，2560 × 1600）".to_owned(),
        Some(other) => format!("{other}（驱动上报值）"),
        None => "无法读取（旧版驱动未提供此只读属性）".to_owned(),
    }
}

fn format_value_display(parameter: &Parameter, value: i64) -> String {
    match parameter.kind {
        ParameterKind::Bool => {
            if value != 0 {
                "开启 (1)".to_owned()
            } else {
                "关闭 (0)".to_owned()
            }
        }
        _ => {
            if let Some(label) = mode_label(parameter.name, value) {
                format!("{value}（{label}）")
            } else {
                value.to_string()
            }
        }
    }
}

fn set_status(widgets: &UiWidgets, tone: StatusTone, message: &str) {
    widgets.status_box.remove_css_class("status-info");
    widgets.status_box.remove_css_class("status-success");
    widgets.status_box.remove_css_class("status-error");
    match tone {
        StatusTone::Info => widgets.status_box.add_css_class("status-info"),
        StatusTone::Success => widgets.status_box.add_css_class("status-success"),
        StatusTone::Error => widgets.status_box.add_css_class("status-error"),
    }
    widgets.status_label.set_text(message);
}

fn clear_box(container: &GtkBox) {
    while let Some(child) = container.first_child() {
        container.remove(&child);
    }
}

fn sync_dirty_and_visibility(state: &Rc<RefCell<UiState>>, widgets: &UiWidgets) {
    let (total_dirty, has_device, applying, nav_target, query) = {
        let state_ref = state.borrow();
        let mut group_dirty: HashMap<&'static str, usize> = HashMap::new();
        let mut total_dirty = 0usize;

        for section in &state_ref.sections {
            let mut section_dirty = 0usize;
            for row in &section.rows {
                let Some(control) = &row.control else {
                    continue;
                };
                let Some(&original) = state_ref.originals.get(row.parameter.name) else {
                    continue;
                };
                let current = control.value();
                let is_dirty = current != original;

                if is_dirty {
                    section_dirty += 1;
                    total_dirty += 1;
                    row.container.add_css_class("param-row-dirty");
                    row.dirty_tag.set_text(&format!(
                        "原值 {}",
                        format_value_display(row.parameter, original)
                    ));
                    row.dirty_tag.set_visible(true);
                } else {
                    row.container.remove_css_class("param-row-dirty");
                    row.dirty_tag.set_visible(false);
                }

                if let Some(reset_button) = &row.reset_button {
                    reset_button.set_visible(is_dirty);
                    reset_button.set_sensitive(!state_ref.applying);
                }
                if let Some(badge) = &row.mode_badge {
                    if let Some(text) = mode_label(row.parameter.name, current) {
                        badge.set_text(text);
                        badge.set_visible(true);
                    } else {
                        badge.set_visible(false);
                    }
                }
            }
            group_dirty.insert(section.group_name, section_dirty);
        }

        for sidebar_group in &widgets.sidebar_groups {
            let count = group_dirty
                .get(sidebar_group.group_name)
                .copied()
                .unwrap_or(0);
            if count > 0 {
                sidebar_group.dirty_pill.set_text(&count.to_string());
                sidebar_group.dirty_pill.set_visible(true);
            } else {
                sidebar_group.dirty_pill.set_visible(false);
            }
        }

        (
            total_dirty,
            state_ref.current_device.is_some(),
            state_ref.applying,
            state_ref.nav_target,
            state_ref.search_query.clone(),
        )
    };

    if total_dirty > 0 {
        widgets.modified_nav_pill.set_text(&total_dirty.to_string());
        widgets.modified_nav_pill.set_visible(true);
        widgets
            .apply_button
            .set_label(&format!("应用修改 ({total_dirty})"));
        widgets.apply_button.add_css_class("suggested-action");
    } else {
        widgets.modified_nav_pill.set_visible(false);
        widgets.apply_button.set_label("应用修改");
        widgets.apply_button.remove_css_class("suggested-action");
    }

    let can_modify = has_device && !applying && total_dirty > 0;
    widgets.apply_button.set_sensitive(can_modify);
    widgets.discard_button.set_sensitive(can_modify);
    widgets.defaults_button.set_sensitive(has_device && !applying);
    widgets.refresh_button.set_sensitive(!applying);
    widgets
        .device_dropdown
        .set_sensitive(!applying && state.borrow().devices.len() > 1);

    // 根据当前导航与搜索条件切换可见区域。
    let trimmed_query = query.trim();
    let searching = !trimmed_query.is_empty();

    if !has_device {
        widgets.search_banner.set_visible(false);
        widgets.groups_container.set_visible(false);
        widgets.diagnostics_box.set_visible(false);
        widgets.empty_title.set_text("未检测到可用的触控设备");
        widgets.empty_detail.set_text(
            "未在/sys/bus/spi/devices/*/algo下发现包含peak_threshold的设备目录。请确认Himax HX83121A驱动已加载后点击“刷新”。",
        );
        widgets.empty_box.set_visible(true);
        return;
    }

    if !searching && nav_target == NavTarget::Diagnostics {
        widgets.search_banner.set_visible(false);
        widgets.groups_container.set_visible(false);
        widgets.empty_box.set_visible(false);
        widgets.diagnostics_box.set_visible(true);
        return;
    }

    widgets.diagnostics_box.set_visible(false);
    widgets.groups_container.set_visible(true);

    let state_ref = state.borrow();
    let mut visible_rows_total = 0usize;

    for section in &state_ref.sections {
        let group_allowed = if searching {
            true
        } else {
            match nav_target {
                NavTarget::All | NavTarget::Modified => true,
                NavTarget::Group(name) => section.group_name == name,
                NavTarget::Diagnostics => false,
            }
        };

        let mut visible_in_section = 0usize;
        for row in &section.rows {
            let show_row = if !group_allowed {
                false
            } else if searching {
                row.parameter.matches_query(trimmed_query)
            } else if nav_target == NavTarget::Modified {
                row.control
                    .as_ref()
                    .zip(state_ref.originals.get(row.parameter.name))
                    .is_some_and(|(control, &original)| control.value() != original)
            } else {
                true
            };

            row.container.set_visible(show_row);
            if let Some(separator) = &row.separator {
                separator.set_visible(show_row && visible_in_section > 0);
            }
            if show_row {
                visible_in_section += 1;
                visible_rows_total += 1;
            }
        }

        section.wrapper.set_visible(visible_in_section > 0);
    }

    if searching {
        widgets.search_summary.set_text(&format!(
            "搜索“{trimmed_query}”：共找到{visible_rows_total}项匹配参数"
        ));
        widgets.search_banner.set_visible(true);
    } else {
        widgets.search_banner.set_visible(false);
    }

    if visible_rows_total == 0 {
        widgets.groups_container.set_visible(false);
        if searching {
            widgets.empty_title.set_text("未找到匹配的参数");
            widgets
                .empty_detail
                .set_text("请尝试搜索英文参数名、中文名称或功能关键词，或清空搜索框恢复分组视图。");
        } else if nav_target == NavTarget::Modified {
            widgets.empty_title.set_text("当前没有待应用的修改");
            widgets.empty_detail.set_text(
                "调整任意参数后，未提交的草稿会汇总在此处，便于核对后通过一次提权批量写入。",
            );
        } else {
            widgets.empty_title.set_text("当前分组暂无可显示的参数");
            widgets
                .empty_detail
                .set_text("请点击“刷新”重新读取设备状态。");
        }
        widgets.empty_box.set_visible(true);
    } else {
        widgets.empty_box.set_visible(false);
    }
}

fn format_parameter_meta(parameter: &Parameter, coord_scale: u8) -> (String, String) {
    let default_value = parameter.driver_default(coord_scale);
    let default_short = match parameter.kind {
        ParameterKind::Bool => {
            if default_value != 0 {
                "开启".to_owned()
            } else {
                "关闭".to_owned()
            }
        }
        _ => default_value.to_string(),
    };
    let tooltip = format!(
        "类型 {}，允许范围 {}..={}，驱动默认值 {}",
        parameter.kind.label(),
        parameter.min,
        parameter.max,
        format_value_display(parameter, default_value)
    );
    let label = match parameter.kind {
        ParameterKind::Bool => format!("bool · 默认 {default_short}"),
        ParameterKind::U8 if parameter.max < i64::from(u8::MAX) => {
            format!("u8 · {}..={} · 默认 {default_short}", parameter.min, parameter.max)
        }
        _ => format!("{} · 默认 {default_short}", parameter.kind.label()),
    };
    (label, tooltip)
}

fn build_parameter_row(
    parameter: &'static Parameter,
    value: Result<i64, std::io::Error>,
    coord_scale: u8,
    state: &Rc<RefCell<UiState>>,
    widgets: &UiWidgets,
    separator: Option<Separator>,
) -> ParameterRowWidgets {
    let row = GtkBox::new(Orientation::Horizontal, 12);
    row.add_css_class("param-row");

    let left = GtkBox::new(Orientation::Vertical, 4);
    left.set_hexpand(true);
    left.set_valign(Align::Center);

    let title_line = GtkBox::new(Orientation::Horizontal, 8);
    let title = Label::new(Some(parameter.title));
    title.set_xalign(0.0);
    title.set_wrap(true);
    title.set_wrap_mode(gtk::pango::WrapMode::WordChar);
    title.set_width_chars(1);
    title.add_css_class("param-title");
    title_line.append(&title);

    let dirty_tag = Label::new(None);
    dirty_tag.add_css_class("param-dirty-tag");
    dirty_tag.set_valign(Align::Center);
    dirty_tag.set_visible(false);
    title_line.append(&dirty_tag);
    left.append(&title_line);

    let meta_line = GtkBox::new(Orientation::Horizontal, 8);
    let key = Label::new(Some(parameter.name));
    key.set_xalign(0.0);
    key.set_selectable(true);
    key.add_css_class("param-key");
    meta_line.append(&key);

    let (meta_text, meta_tooltip) = format_parameter_meta(parameter, coord_scale);
    let meta = Label::new(Some(&meta_text));
    meta.set_xalign(0.0);
    meta.set_tooltip_text(Some(&meta_tooltip));
    meta.add_css_class("param-meta");
    meta_line.append(&meta);
    left.append(&meta_line);

    let desc = Label::new(Some(parameter.description));
    desc.set_xalign(0.0);
    desc.set_wrap(true);
    desc.set_wrap_mode(gtk::pango::WrapMode::WordChar);
    desc.set_width_chars(1);
    desc.set_max_width_chars(48);
    desc.add_css_class("param-desc");
    left.append(&desc);

    row.append(&left);

    let right = GtkBox::new(Orientation::Vertical, 4);
    right.set_halign(Align::End);
    right.set_valign(Align::Center);

    match value {
        Ok(current) => {
            let control_row = GtkBox::new(Orientation::Horizontal, 6);
            control_row.set_halign(Align::End);

            let reset_button = Button::from_icon_name("edit-undo-symbolic");
            reset_button.add_css_class("flat");
            reset_button.set_tooltip_text(Some("恢复当前设备值"));
            reset_button.set_visible(false);
            control_row.append(&reset_button);

            let control = match parameter.kind {
                ParameterKind::Bool => {
                    let widget = Switch::new();
                    widget.set_active(current != 0);
                    widget.set_valign(Align::Center);
                    {
                        let state = Rc::clone(state);
                        let widgets = widgets.clone();
                        widget.connect_active_notify(move |_| {
                            if state.borrow().refreshing {
                                return;
                            }
                            sync_dirty_and_visibility(&state, &widgets);
                        });
                    }
                    control_row.append(&widget);
                    Control::Switch(widget)
                }
                _ => {
                    let (step, page) = parameter.spin_steps();
                    let adjustment = gtk::Adjustment::new(
                        current as f64,
                        parameter.min as f64,
                        parameter.max as f64,
                        step,
                        page,
                        0.0,
                    );
                    let widget = SpinButton::new(Some(&adjustment), step, 0);
                    widget.set_numeric(true);
                    widget.set_width_chars(9);
                    widget.set_max_width_chars(11);
                    widget.set_valign(Align::Center);
                    {
                        let state = Rc::clone(state);
                        let widgets = widgets.clone();
                        widget.connect_value_changed(move |_| {
                            if state.borrow().refreshing {
                                return;
                            }
                            sync_dirty_and_visibility(&state, &widgets);
                        });
                    }
                    control_row.append(&widget);
                    Control::Spin(widget)
                }
            };

            right.append(&control_row);

            let mode_badge = mode_label(parameter.name, current).map(|label| {
                let badge = Label::new(Some(label));
                badge.set_halign(Align::End);
                badge.add_css_class("mode-badge");
                right.append(&badge);
                badge
            });

            {
                let state = Rc::clone(state);
                let widgets = widgets.clone();
                let control_clone = control.clone();
                let param_name = parameter.name;
                reset_button.connect_clicked(move |_| {
                    let original = state.borrow().originals.get(param_name).copied();
                    if let Some(original) = original {
                        control_clone.set_value(original);
                        sync_dirty_and_visibility(&state, &widgets);
                    }
                });
            }

            row.append(&right);

            ParameterRowWidgets {
                parameter,
                container: row,
                separator,
                control: Some(control),
                dirty_tag,
                mode_badge,
                reset_button: Some(reset_button),
            }
        }
        Err(_) => {
            let error = Label::new(Some("无法读取"));
            error.add_css_class("error");
            right.append(&error);
            row.append(&right);

            ParameterRowWidgets {
                parameter,
                container: row,
                separator,
                control: None,
                dirty_tag,
                mode_badge: None,
                reset_button: None,
            }
        }
    }
}

fn load_device(device: PathBuf, state: &Rc<RefCell<UiState>>, widgets: &UiWidgets) {
    state.borrow_mut().refreshing = true;
    clear_box(&widgets.groups_container);

    let coord_scale_raw = fs::read_to_string(device.join("coord_scale"))
        .ok()
        .map(|value| value.trim().to_owned())
        .filter(|value| !value.is_empty());
    let parsed_coord_scale = coord_scale_raw
        .as_deref()
        .and_then(|value| value.parse::<u8>().ok());
    let effective_coord_scale = parsed_coord_scale.unwrap_or(1);

    let mut controls = HashMap::new();
    let mut originals = HashMap::new();
    let mut sections = Vec::with_capacity(PARAMETER_GROUPS.len());
    let mut loaded = 0usize;
    let mut failed = 0usize;

    for group in PARAMETER_GROUPS {
        let wrapper = GtkBox::new(Orientation::Vertical, 8);

        let header = GtkBox::new(Orientation::Horizontal, 8);
        let title = Label::new(Some(group.name));
        title.set_xalign(0.0);
        title.add_css_class("group-title");
        header.append(&title);

        let stage = Label::new(Some(group.stage));
        stage.add_css_class("stage-pill");
        stage.set_valign(Align::Center);
        header.append(&stage);
        wrapper.append(&header);

        let group_desc = Label::new(Some(group.description));
        group_desc.set_xalign(0.0);
        group_desc.set_wrap(true);
        group_desc.set_wrap_mode(gtk::pango::WrapMode::WordChar);
        group_desc.set_width_chars(1);
        group_desc.set_max_width_chars(56);
        group_desc.add_css_class("group-desc");
        wrapper.append(&group_desc);

        let card = GtkBox::new(Orientation::Vertical, 0);
        card.add_css_class("param-card");

        let mut rows = Vec::new();
        for parameter in PARAMETERS.iter().filter(|param| param.group == group.name) {
            let separator = if rows.is_empty() {
                None
            } else {
                let sep = Separator::new(Orientation::Horizontal);
                card.append(&sep);
                Some(sep)
            };

            let read_result = read_parameter(&device, parameter);
            if let Ok(value) = &read_result {
                originals.insert(parameter.name, *value);
                loaded += 1;
            } else {
                failed += 1;
            }

            let row_widgets = build_parameter_row(
                parameter,
                read_result,
                effective_coord_scale,
                state,
                widgets,
                separator,
            );
            if let Some(control) = &row_widgets.control {
                controls.insert(parameter.name, control.clone());
            }
            card.append(&row_widgets.container);
            rows.push(row_widgets);
        }

        wrapper.append(&card);
        widgets.groups_container.append(&wrapper);
        sections.push(GroupSectionWidgets {
            group_name: group.name,
            wrapper,
            rows,
        });
    }

    let stats = fs::read_to_string(device.join("stats"))
        .map(|value| value.trim_end().to_owned())
        .unwrap_or_else(|error| format!("无法读取stats：{error}"));
    let contacts_log = fs::read_to_string(device.join("contacts_log"))
        .map(|value| value.trim_end().to_owned())
        .unwrap_or_else(|error| format!("无法读取contacts_log：{error}"));

    let friendly_name = friendly_device_name(&device);
    let scale_badge_text = format_coord_scale_badge(coord_scale_raw.as_deref());
    widgets
        .subtitle
        .set_text(&format!("{friendly_name} · {scale_badge_text}"));
    widgets
        .device_dropdown
        .set_tooltip_text(Some(&device.display().to_string()));
    widgets.scale_badge.set_text(&scale_badge_text);
    widgets
        .diag_device_label
        .set_text(&device.display().to_string());
    widgets
        .diag_scale_label
        .set_text(&format_coord_scale_detail(coord_scale_raw.as_deref()));
    widgets.diag_stats_label.set_text(&stats);
    widgets.diag_contacts_label.set_text(&contacts_log);

    {
        let mut state_mut = state.borrow_mut();
        state_mut.current_device = Some(device.clone());
        state_mut.coord_scale = parsed_coord_scale;
        state_mut.controls = controls;
        state_mut.originals = originals;
        state_mut.sections = sections;
        state_mut.refreshing = false;
    }

    let failure_text = if failed == 0 {
        String::new()
    } else {
        format!("；{failed}个参数无法读取")
    };
    let coord_scale_status = coord_scale_raw.as_deref().unwrap_or("无法读取");
    set_status(
        widgets,
        StatusTone::Info,
        &format!(
            "已从{friendly_name}读取{loaded}个参数，coord_scale={coord_scale_status}{failure_text}。"
        ),
    );
    sync_dirty_and_visibility(state, widgets);
}

fn reload_originals_after_failure(device: &Path, state: &Rc<RefCell<UiState>>) {
    let mut state_mut = state.borrow_mut();
    for parameter in PARAMETERS {
        if let Ok(value) = read_parameter(device, parameter) {
            state_mut.originals.insert(parameter.name, value);
        }
    }
}

fn refresh_devices(state: &Rc<RefCell<UiState>>, widgets: &UiWidgets) {
    let devices = match discover_devices() {
        Ok(devices) => devices,
        Err(error) => {
            set_status(
                widgets,
                StatusTone::Error,
                &format!("错误：无法扫描SPI设备：{error}"),
            );
            return;
        }
    };

    let previous = state.borrow().current_device.clone();
    {
        let mut state_mut = state.borrow_mut();
        state_mut.refreshing = true;
        state_mut.devices = devices.clone();
        state_mut.current_device = None;
        state_mut.coord_scale = None;
        state_mut.controls.clear();
        state_mut.originals.clear();
        state_mut.sections.clear();
    }

    let labels: Vec<String> = if devices.is_empty() {
        vec!["未发现设备".to_owned()]
    } else {
        devices.iter().map(|path| friendly_device_name(path)).collect()
    };
    let label_refs: Vec<&str> = labels.iter().map(String::as_str).collect();
    let model = StringList::new(&label_refs);
    widgets.device_dropdown.set_model(Some(&model));

    let active = previous
        .as_ref()
        .and_then(|path| devices.iter().position(|candidate| candidate == path))
        .unwrap_or(0);
    widgets.device_dropdown.set_selected(active as u32);
    state.borrow_mut().refreshing = false;

    if let Some(device) = devices.get(active) {
        load_device(device.clone(), state, widgets);
    } else {
        clear_box(&widgets.groups_container);
        widgets.subtitle.set_text("未检测到HX83121A触控设备");
        widgets.scale_badge.set_text("coord_scale：无法读取");
        widgets.diag_device_label.set_text("未找到设备");
        widgets.diag_scale_label.set_text("无法读取");
        widgets.diag_stats_label.set_text("未获取到stats。");
        widgets.diag_contacts_label.set_text("未获取到contacts_log。");
        set_status(
            widgets,
            StatusTone::Error,
            "未找到HX83121A的algo参数组。请确认驱动已加载后刷新。",
        );
        sync_dirty_and_visibility(state, widgets);
    }
}

fn restore_driver_defaults(state: &Rc<RefCell<UiState>>, widgets: &UiWidgets) {
    let (coord_scale, controls_to_set, pending_diff) = {
        let state_ref = state.borrow();
        if state_ref.applying {
            return;
        }
        if state_ref.current_device.is_none() {
            set_status(widgets, StatusTone::Error, "尚无可恢复默认值的设备。");
            return;
        }

        let effective_scale = state_ref.coord_scale.unwrap_or(1);
        let mut targets = Vec::new();
        let mut diff_from_device = 0usize;

        for parameter in PARAMETERS {
            let Some(control) = state_ref.controls.get(parameter.name) else {
                continue;
            };
            let default_value = parameter.driver_default(effective_scale);
            targets.push((control.clone(), default_value));
            if state_ref
                .originals
                .get(parameter.name)
                .is_some_and(|&original| original != default_value)
            {
                diff_from_device += 1;
            }
        }

        (state_ref.coord_scale, targets, diff_from_device)
    };

    state.borrow_mut().refreshing = true;
    for (control, value) in controls_to_set {
        control.set_value(value);
    }
    state.borrow_mut().refreshing = false;

    let scale_note = match coord_scale {
        Some(scale) => format!("coord_scale={scale}"),
        None => "未读取到coord_scale，按1x默认计算".to_owned(),
    };
    if pending_diff == 0 {
        set_status(
            widgets,
            StatusTone::Info,
            &format!("当前所有已读取参数均与驱动默认值一致（{scale_note}）。"),
        );
    } else {
        set_status(
            widgets,
            StatusTone::Info,
            &format!(
                "已将草稿填入驱动默认值（{scale_note}），共{pending_diff}项与当前设备值不同，点击“应用修改”生效。"
            ),
        );
    }
    sync_dirty_and_visibility(state, widgets);
}

fn collect_changes(state: &Rc<RefCell<UiState>>) -> Result<Option<(PathBuf, Vec<String>)>, String> {
    let state_ref = state.borrow();
    let Some(device) = state_ref.current_device.clone() else {
        return Err("尚未找到可用的触控设备".to_owned());
    };

    let mut changes = Vec::new();
    for parameter in PARAMETERS {
        let Some(control) = state_ref.controls.get(parameter.name) else {
            continue;
        };
        let Some(&original) = state_ref.originals.get(parameter.name) else {
            continue;
        };

        let value = control.value();
        validate_value(parameter, &value.to_string()).map_err(|error| error.to_string())?;
        if value != original {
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

fn apply_changes(state: &Rc<RefCell<UiState>>, widgets: &UiWidgets) {
    if state.borrow().applying {
        return;
    }

    let (device, changes) = match collect_changes(state) {
        Ok(Some(changes)) => changes,
        Ok(None) => {
            set_status(widgets, StatusTone::Info, "没有待应用的修改。");
            sync_dirty_and_visibility(state, widgets);
            return;
        }
        Err(error) => {
            set_status(widgets, StatusTone::Error, &format!("错误：{error}"));
            return;
        }
    };

    let helper = match helper_path() {
        Ok(path) => path,
        Err(error) => {
            set_status(widgets, StatusTone::Error, &format!("错误：{error}"));
            return;
        }
    };
    let pkexec = option_env!("PKEXEC_PATH").unwrap_or(FALLBACK_PKEXEC);
    if !Path::new(pkexec).is_absolute() {
        set_status(widgets, StatusTone::Error, "错误：pkexec路径不是绝对路径。");
        return;
    }

    let change_count = changes.len();
    state.borrow_mut().applying = true;
    set_status(
        widgets,
        StatusTone::Info,
        &format!("正在等待权限认证并应用{change_count}项修改…"),
    );
    sync_dirty_and_visibility(state, widgets);

    let (tx, rx) = mpsc::channel();
    let pkexec_owned = pkexec.to_owned();
    let device_for_thread = device.clone();
    thread::spawn(move || {
        let output = Command::new(&pkexec_owned)
            .env_clear()
            .current_dir("/")
            .arg(&helper)
            .arg("--device")
            .arg(&device_for_thread)
            .arg("set")
            .args(&changes)
            .output();
        let _ = tx.send(output);
    });

    let state = Rc::clone(state);
    let widgets = widgets.clone();
    gtk::glib::timeout_add_local(Duration::from_millis(40), move || match rx.try_recv() {
        Ok(result) => {
            state.borrow_mut().applying = false;
            match result {
                Ok(output) if output.status.success() => {
                    load_device(device.clone(), &state, &widgets);
                    set_status(
                        &widgets,
                        StatusTone::Success,
                        &format!("已应用{change_count}项修改并重新读取。"),
                    );
                }
                Ok(output) => {
                    // 仅同步设备当前原值，保留用户未写入成功的草稿。
                    reload_originals_after_failure(&device, &state);
                    let detail = String::from_utf8_lossy(&output.stderr).trim().to_owned();
                    let message = if output.status.code() == Some(126) {
                        "已取消权限认证，草稿已保留。".to_owned()
                    } else if detail.is_empty() {
                        "错误：提权写入失败，未成功的草稿已保留。".to_owned()
                    } else {
                        format!("错误：提权写入失败，未成功的草稿已保留。{detail}")
                    };
                    set_status(&widgets, StatusTone::Error, &message);
                    sync_dirty_and_visibility(&state, &widgets);
                }
                Err(error) => {
                    set_status(
                        &widgets,
                        StatusTone::Error,
                        &format!("错误：无法启动pkexec：{error}"),
                    );
                    sync_dirty_and_visibility(&state, &widgets);
                }
            }
            gtk::glib::ControlFlow::Break
        }
        Err(mpsc::TryRecvError::Empty) => gtk::glib::ControlFlow::Continue,
        Err(mpsc::TryRecvError::Disconnected) => {
            state.borrow_mut().applying = false;
            set_status(
                &widgets,
                StatusTone::Error,
                "错误：提权任务异常中断，草稿已保留。",
            );
            sync_dirty_and_visibility(&state, &widgets);
            gtk::glib::ControlFlow::Break
        }
    });
}

fn make_sidebar_nav_row(title: &str, count_text: Option<&str>) -> (ListBoxRow, Label) {
    let row = ListBoxRow::new();
    let content = GtkBox::new(Orientation::Horizontal, 8);
    content.add_css_class("sidebar-row");

    let label = Label::new(Some(title));
    label.set_xalign(0.0);
    label.set_hexpand(true);
    content.append(&label);

    let dirty_pill = Label::new(None);
    dirty_pill.add_css_class("dirty-pill");
    dirty_pill.set_visible(false);
    content.append(&dirty_pill);

    if let Some(count) = count_text {
        let count_label = Label::new(Some(count));
        count_label.add_css_class("sidebar-count");
        content.append(&count_label);
    }

    row.set_child(Some(&content));
    (row, dirty_pill)
}

fn build_diagnostics_panel(
    state: &Rc<RefCell<UiState>>,
    refresh_trigger: &Button,
) -> (GtkBox, Label, Label, Label, Label) {
    let box_root = GtkBox::new(Orientation::Vertical, 16);
    box_root.set_visible(false);

    let header = GtkBox::new(Orientation::Horizontal, 12);
    let title_box = GtkBox::new(Orientation::Vertical, 4);
    title_box.set_hexpand(true);
    let title = Label::new(Some("诊断信息"));
    title.set_xalign(0.0);
    title.add_css_class("group-title");
    title_box.append(&title);

    let desc = Label::new(Some(
        "以下只读信息来自驱动sysfs节点，不参与写操作。点击“刷新诊断”或顶部“刷新”可获取最新快照。",
    ));
    desc.set_xalign(0.0);
    desc.set_wrap(true);
    desc.set_wrap_mode(gtk::pango::WrapMode::WordChar);
    desc.set_width_chars(1);
    desc.add_css_class("group-desc");
    title_box.append(&desc);
    header.append(&title_box);

    let refresh_diag_button = Button::with_label("刷新诊断");
    refresh_diag_button.set_valign(Align::Center);
    {
        let refresh_trigger = refresh_trigger.clone();
        let state = Rc::clone(state);
        refresh_diag_button.connect_clicked(move |_| {
            if !state.borrow().applying {
                refresh_trigger.emit_clicked();
            }
        });
    }
    header.append(&refresh_diag_button);
    box_root.append(&header);

    // 概览卡片
    let summary_card = GtkBox::new(Orientation::Vertical, 0);
    summary_card.add_css_class("param-card");
    summary_card.set_margin_top(2);

    let dev_row = GtkBox::new(Orientation::Horizontal, 12);
    dev_row.add_css_class("param-row");
    let dev_key = Label::new(Some("设备路径"));
    dev_key.set_xalign(0.0);
    dev_key.add_css_class("param-title");
    dev_row.append(&dev_key);
    let diag_device_label = Label::new(Some("尚未读取"));
    diag_device_label.set_xalign(1.0);
    diag_device_label.set_hexpand(true);
    diag_device_label.set_selectable(true);
    diag_device_label.set_wrap(true);
    diag_device_label.set_wrap_mode(gtk::pango::WrapMode::Char);
    diag_device_label.set_width_chars(1);
    diag_device_label.add_css_class("param-key");
    dev_row.append(&diag_device_label);
    summary_card.append(&dev_row);

    summary_card.append(&Separator::new(Orientation::Horizontal));

    let scale_row = GtkBox::new(Orientation::Horizontal, 12);
    scale_row.add_css_class("param-row");
    let scale_key = Label::new(Some("坐标缩放（coord_scale）"));
    scale_key.set_xalign(0.0);
    scale_key.add_css_class("param-title");
    scale_row.append(&scale_key);
    let diag_scale_label = Label::new(Some("尚未读取"));
    diag_scale_label.set_xalign(1.0);
    diag_scale_label.set_hexpand(true);
    diag_scale_label.set_selectable(true);
    diag_scale_label.set_wrap(true);
    diag_scale_label.set_wrap_mode(gtk::pango::WrapMode::WordChar);
    diag_scale_label.set_width_chars(1);
    scale_row.append(&diag_scale_label);
    summary_card.append(&scale_row);
    box_root.append(&summary_card);

    // stats 卡片
    let stats_section = GtkBox::new(Orientation::Vertical, 6);
    let stats_title = Label::new(Some("流水线计数（stats）"));
    stats_title.set_xalign(0.0);
    stats_title.add_css_class("param-title");
    stats_section.append(&stats_title);

    let diag_stats_label = Label::new(Some("尚未读取统计数据。"));
    diag_stats_label.set_xalign(0.0);
    diag_stats_label.set_selectable(true);
    diag_stats_label.add_css_class("diag-pre");
    let stats_scroll = ScrolledWindow::new();
    stats_scroll.set_policy(PolicyType::Automatic, PolicyType::Never);
    stats_scroll.set_propagate_natural_height(true);
    stats_scroll.set_child(Some(&diag_stats_label));
    stats_section.append(&stats_scroll);
    box_root.append(&stats_section);

    // contacts_log 卡片
    let contacts_section = GtkBox::new(Orientation::Vertical, 6);
    let contacts_title = Label::new(Some("最近起触记录（contacts_log）"));
    contacts_title.set_xalign(0.0);
    contacts_title.add_css_class("param-title");
    contacts_section.append(&contacts_title);

    let diag_contacts_label = Label::new(Some("尚未读取起触记录。"));
    diag_contacts_label.set_xalign(0.0);
    diag_contacts_label.set_selectable(true);
    diag_contacts_label.add_css_class("diag-pre");
    let contacts_scroll = ScrolledWindow::new();
    contacts_scroll.set_policy(PolicyType::Automatic, PolicyType::Never);
    contacts_scroll.set_propagate_natural_height(true);
    contacts_scroll.set_child(Some(&diag_contacts_label));
    contacts_section.append(&contacts_scroll);
    box_root.append(&contacts_section);

    (
        box_root,
        diag_device_label,
        diag_scale_label,
        diag_stats_label,
        diag_contacts_label,
    )
}

fn build_ui(application: &Application) {
    configure_theme_and_icons();

    let window = ApplicationWindow::builder()
        .application(application)
        .title("触摸屏调参")
        .icon_name(ICON_NAME)
        .default_width(880)
        .default_height(620)
        .build();

    // 标题栏
    let header_bar = HeaderBar::new();
    let app_icon = Image::from_icon_name(ICON_NAME);
    app_icon.set_pixel_size(20);
    app_icon.set_margin_start(4);
    header_bar.pack_start(&app_icon);

    let refresh_button = Button::with_label("刷新");
    refresh_button.set_tooltip_text(Some("重新扫描SPI设备并读取当前参数与诊断信息"));
    header_bar.pack_start(&refresh_button);

    let title_box = GtkBox::new(Orientation::Vertical, 0);
    title_box.set_valign(Align::Center);
    let main_title = Label::new(Some("触摸屏调参"));
    main_title.add_css_class("title");
    let subtitle = Label::new(Some("正在扫描设备…"));
    subtitle.set_ellipsize(gtk::pango::EllipsizeMode::End);
    subtitle.add_css_class("subtitle-label");
    title_box.append(&main_title);
    title_box.append(&subtitle);
    header_bar.set_title_widget(Some(&title_box));

    let discard_button = Button::with_label("放弃修改");
    discard_button.set_tooltip_text(Some("放弃全部未应用的草稿并重新读取当前设备值"));
    discard_button.set_sensitive(false);
    let apply_button = Button::with_label("应用修改");
    apply_button.set_tooltip_text(Some("通过Polkit提权一次性写入全部已修改参数"));
    apply_button.set_sensitive(false);
    header_bar.pack_end(&apply_button);
    header_bar.pack_end(&discard_button);

    window.set_titlebar(Some(&header_bar));

    let root = GtkBox::new(Orientation::Vertical, 0);

    // 顶部设备与范围提示栏
    let context_bar = GtkBox::new(Orientation::Horizontal, 10);
    context_bar.add_css_class("context-bar");
    let device_label = Label::new(Some("设备"));
    device_label.add_css_class("param-title");
    context_bar.append(&device_label);

    let device_dropdown = DropDown::from_strings(&["正在扫描…"]);
    device_dropdown.set_sensitive(false);
    context_bar.append(&device_dropdown);

    let scale_badge = Label::new(Some("缩放：读取中"));
    scale_badge.add_css_class("scale-badge");
    context_bar.append(&scale_badge);

    let persist_note = Label::new(Some("修改仅在当前驱动周期生效，重启后恢复默认"));
    persist_note.set_xalign(1.0);
    persist_note.set_hexpand(true);
    persist_note.set_ellipsize(gtk::pango::EllipsizeMode::End);
    persist_note.add_css_class("hint-note");
    context_bar.append(&persist_note);

    let defaults_button = Button::with_label("恢复驱动默认值");
    defaults_button.set_tooltip_text(Some(
        "按当前coord_scale将全部参数草稿填入驱动默认值（需点击“应用修改”才会写入）",
    ));
    defaults_button.set_sensitive(false);
    context_bar.append(&defaults_button);
    root.append(&context_bar);

    // 主工作区：左侧导航 + 右侧内容
    let workspace = GtkBox::new(Orientation::Horizontal, 0);
    workspace.set_vexpand(true);

    // 左侧导航栏
    let sidebar_pane = GtkBox::new(Orientation::Vertical, 6);
    sidebar_pane.set_width_request(192);
    sidebar_pane.add_css_class("sidebar-pane");

    let search_entry = SearchEntry::new();
    search_entry.set_placeholder_text(Some("搜索参数…"));
    search_entry.set_width_chars(10);
    search_entry.set_margin_top(10);
    search_entry.set_margin_bottom(4);
    search_entry.set_margin_start(8);
    search_entry.set_margin_end(8);
    sidebar_pane.append(&search_entry);

    let sidebar_scroll = ScrolledWindow::new();
    sidebar_scroll.set_policy(PolicyType::Never, PolicyType::Automatic);
    sidebar_scroll.set_vexpand(true);

    let sidebar_list = ListBox::new();
    sidebar_list.set_selection_mode(SelectionMode::Single);
    sidebar_list.add_css_class("navigation-sidebar");

    let state = Rc::new(RefCell::new(UiState::new()));
    let mut nav_rows = Vec::new();
    let mut sidebar_groups = Vec::new();

    let all_count = PARAMETERS.len().to_string();
    let (all_row, _) = make_sidebar_nav_row("全部参数", Some(&all_count));
    sidebar_list.append(&all_row);
    nav_rows.push((all_row, NavTarget::All));

    let (modified_row, modified_nav_pill) = make_sidebar_nav_row("已修改", None);
    sidebar_list.append(&modified_row);
    nav_rows.push((modified_row, NavTarget::Modified));

    let (diag_row, _) = make_sidebar_nav_row("诊断信息", None);
    sidebar_list.append(&diag_row);
    nav_rows.push((diag_row, NavTarget::Diagnostics));

    let section_header_row = ListBoxRow::new();
    section_header_row.set_selectable(false);
    section_header_row.set_activatable(false);
    let section_header_box = GtkBox::new(Orientation::Vertical, 4);
    section_header_box.append(&Separator::new(Orientation::Horizontal));
    let section_label = Label::new(Some("参数分组"));
    section_label.set_xalign(0.0);
    section_label.add_css_class("sidebar-section-label");
    section_header_box.append(&section_label);
    section_header_row.set_child(Some(&section_header_box));
    sidebar_list.append(&section_header_row);

    let mut default_group_row: Option<ListBoxRow> = None;
    for group in PARAMETER_GROUPS {
        let count = PARAMETERS
            .iter()
            .filter(|param| param.group == group.name)
            .count()
            .to_string();
        let (row, dirty_pill) = make_sidebar_nav_row(group.name, Some(&count));
        if default_group_row.is_none() {
            default_group_row = Some(row.clone());
        }
        sidebar_list.append(&row);
        nav_rows.push((row, NavTarget::Group(group.name)));
        sidebar_groups.push(SidebarGroupRow {
            group_name: group.name,
            dirty_pill,
        });
    }

    state.borrow_mut().nav_rows = nav_rows;
    if let Some(first_group_row) = default_group_row {
        sidebar_list.select_row(Some(&first_group_row));
    }

    sidebar_scroll.set_child(Some(&sidebar_list));
    sidebar_pane.append(&sidebar_scroll);
    workspace.append(&sidebar_pane);
    workspace.append(&Separator::new(Orientation::Vertical));

    // 右侧滚动内容区
    let content_scroll = ScrolledWindow::new();
    content_scroll.set_policy(PolicyType::Never, PolicyType::Automatic);
    content_scroll.set_hexpand(true);
    content_scroll.set_vexpand(true);

    let content_box = GtkBox::new(Orientation::Vertical, 14);
    content_box.set_margin_top(14);
    content_box.set_margin_bottom(20);
    content_box.set_margin_start(16);
    content_box.set_margin_end(16);

    // 搜索结果条
    let search_banner = GtkBox::new(Orientation::Horizontal, 10);
    search_banner.add_css_class("search-banner");
    search_banner.set_visible(false);
    let search_summary = Label::new(None);
    search_summary.set_xalign(0.0);
    search_summary.set_hexpand(true);
    search_summary.set_ellipsize(gtk::pango::EllipsizeMode::End);
    search_banner.append(&search_summary);
    let clear_search_button = Button::with_label("清空搜索");
    clear_search_button.add_css_class("flat");
    {
        let search_entry = search_entry.clone();
        clear_search_button.connect_clicked(move |_| {
            search_entry.set_text("");
        });
    }
    search_banner.append(&clear_search_button);
    content_box.append(&search_banner);

    // 空状态卡片
    let empty_box = GtkBox::new(Orientation::Vertical, 6);
    empty_box.add_css_class("empty-card");
    empty_box.set_visible(false);
    let empty_title = Label::new(None);
    empty_title.set_xalign(0.0);
    empty_title.set_wrap(true);
    empty_title.set_width_chars(1);
    empty_title.add_css_class("group-title");
    let empty_detail = Label::new(None);
    empty_detail.set_xalign(0.0);
    empty_detail.set_wrap(true);
    empty_detail.set_wrap_mode(gtk::pango::WrapMode::WordChar);
    empty_detail.set_width_chars(1);
    empty_detail.add_css_class("group-desc");
    empty_box.append(&empty_title);
    empty_box.append(&empty_detail);
    content_box.append(&empty_box);

    // 参数分组容器
    let groups_container = GtkBox::new(Orientation::Vertical, 22);
    content_box.append(&groups_container);

    // 诊断面板
    let (
        diagnostics_box,
        diag_device_label,
        diag_scale_label,
        diag_stats_label,
        diag_contacts_label,
    ) = build_diagnostics_panel(&state, &refresh_button);
    content_box.append(&diagnostics_box);

    content_scroll.set_child(Some(&content_box));
    workspace.append(&content_scroll);
    root.append(&workspace);

    // 底部状态栏
    let status_box = GtkBox::new(Orientation::Horizontal, 8);
    status_box.add_css_class("status-banner");
    status_box.add_css_class("status-info");
    let status_label = Label::new(Some("正在查找触控设备…"));
    status_label.set_xalign(0.0);
    status_label.set_hexpand(true);
    status_label.set_wrap(true);
    status_label.set_wrap_mode(gtk::pango::WrapMode::WordChar);
    status_label.set_width_chars(1);
    status_label.set_selectable(true);
    status_box.append(&status_label);
    root.append(&status_box);

    window.set_child(Some(&root));

    let widgets = UiWidgets {
        subtitle,
        device_dropdown,
        scale_badge,
        defaults_button,
        refresh_button,
        discard_button,
        apply_button,
        status_box,
        status_label,
        search_entry,
        search_banner,
        search_summary,
        sidebar_list,
        modified_nav_pill,
        sidebar_groups,
        groups_container,
        diagnostics_box,
        diag_device_label,
        diag_scale_label,
        diag_stats_label,
        diag_contacts_label,
        empty_box,
        empty_title,
        empty_detail,
    };

    // 事件绑定
    {
        let state = Rc::clone(&state);
        let widgets_clone = widgets.clone();
        let content_scroll = content_scroll.clone();
        widgets
            .sidebar_list
            .connect_row_selected(move |_, maybe_row| {
                let Some(row) = maybe_row else {
                    return;
                };
                let target = state
                    .borrow()
                    .nav_rows
                    .iter()
                    .find(|(candidate, _)| candidate == row)
                    .map(|(_, target)| *target);
                if let Some(target) = target {
                    state.borrow_mut().nav_target = target;
                    if !widgets_clone.search_entry.text().is_empty() {
                        widgets_clone.search_entry.set_text("");
                    }
                    content_scroll.vadjustment().set_value(0.0);
                    sync_dirty_and_visibility(&state, &widgets_clone);
                }
            });
    }

    {
        let state = Rc::clone(&state);
        let widgets_clone = widgets.clone();
        let content_scroll = content_scroll.clone();
        widgets.search_entry.connect_search_changed(move |entry| {
            state.borrow_mut().search_query = entry.text().to_string();
            content_scroll.vadjustment().set_value(0.0);
            sync_dirty_and_visibility(&state, &widgets_clone);
        });
    }

    {
        let state = Rc::clone(&state);
        let widgets_clone = widgets.clone();
        widgets
            .device_dropdown
            .connect_selected_notify(move |dropdown| {
                let selected_device = {
                    let state_ref = state.borrow();
                    if state_ref.refreshing || state_ref.applying {
                        return;
                    }
                    let index = dropdown.selected() as usize;
                    state_ref.devices.get(index).cloned()
                };
                if let Some(device) = selected_device {
                    load_device(device, &state, &widgets_clone);
                }
            });
    }

    {
        let state = Rc::clone(&state);
        let widgets_clone = widgets.clone();
        widgets.refresh_button.connect_clicked(move |_| {
            if state.borrow().applying {
                return;
            }
            refresh_devices(&state, &widgets_clone);
        });
    }

    {
        let state = Rc::clone(&state);
        let widgets_clone = widgets.clone();
        widgets.discard_button.connect_clicked(move |_| {
            if state.borrow().applying {
                return;
            }
            let device = state.borrow().current_device.clone();
            if let Some(device) = device {
                load_device(device, &state, &widgets_clone);
                set_status(
                    &widgets_clone,
                    StatusTone::Info,
                    "已放弃修改并重新读取当前值。",
                );
            } else {
                set_status(&widgets_clone, StatusTone::Error, "尚无可重新读取的设备。");
            }
        });
    }

    {
        let state = Rc::clone(&state);
        let widgets_clone = widgets.clone();
        widgets.defaults_button.connect_clicked(move |_| {
            restore_driver_defaults(&state, &widgets_clone);
        });
    }

    {
        let state = Rc::clone(&state);
        let widgets_clone = widgets.clone();
        widgets.apply_button.connect_clicked(move |_| {
            apply_changes(&state, &widgets_clone);
        });
    }

    refresh_devices(&state, &widgets);
    window.present();
}

fn main() {
    let application = Application::builder().application_id(APP_ID).build();
    application.connect_activate(build_ui);
    application.run();
}

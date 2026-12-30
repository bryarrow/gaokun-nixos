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
pub struct ParameterGroup {
    pub name: &'static str,
    pub stage: &'static str,
    pub description: &'static str,
}

pub const PARAMETER_GROUPS: &[ParameterGroup] = &[
    ParameterGroup {
        name: "基线",
        stage: "预处理",
        description: "从原始电容帧中扣除无触摸背景基线，抑制温漂与整体电平偏移。",
    },
    ParameterGroup {
        name: "共模滤波",
        stage: "预处理",
        description: "按行或按列扣除安静像素均值，抑制充电器或USB接地引入的条带共模干扰。",
    },
    ParameterGroup {
        name: "时间滤波",
        stage: "预处理",
        description: "逐像素GridIIR时域衰减滤波，抑制低幅随机闪烁；高于动态门限的触摸信号直接旁路。",
    },
    ParameterGroup {
        name: "检测",
        stage: "检测与手掌",
        description: "通过8连通区域搜索、局部极大值筛选与近距峰值合并，从电容网格中提取有效触点候选。",
    },
    ParameterGroup {
        name: "手掌",
        stage: "检测与手掌",
        description: "针对单个宏区域或触点的静态手掌判定规则，过滤大面积、高总信号或低密度按压。",
    },
    ParameterGroup {
        name: "手掌区域",
        stage: "检测与手掌",
        description: "维护时空手部掩码（hand map），记忆手掌停留与落掌周边区域并取消伴随误触。",
    },
    ParameterGroup {
        name: "输出",
        stage: "输出与边缘",
        description: "控制向Linux多点触控输入子系统上报的附加触摸属性。",
    },
    ParameterGroup {
        name: "边缘补偿",
        stage: "输出与边缘",
        description: "补偿屏幕边缘电容灵敏度衰减与质心内偏，并控制多峰合并区域的分割策略。",
    },
    ParameterGroup {
        name: "跟踪",
        stage: "跟踪与滤波",
        description: "管理帧间匈牙利匹配、防抖确认、断触保持以及异常跳变保护。",
    },
    ParameterGroup {
        name: "快速点击",
        stage: "跟踪与滤波",
        description: "落指锚点锁定机制，防止轻点抬手时质心漂移被误判为拖拽或滚动，同时保持轻扫跟手。",
    },
    ParameterGroup {
        name: "坐标滤波",
        stage: "跟踪与滤波",
        description: "One Euro自适应低通坐标滤波，低速移动时强平滑去抖，快速滑动时提高截止频率降低延迟。",
    },
    ParameterGroup {
        name: "控制器",
        stage: "硬件控制",
        description: "控制触摸控制器芯片的空闲低功耗进入策略（位于总线驱动层，不改变检测算法）。",
    },
];

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DefaultValue {
    Fixed(i64),
    /// 随coord_scale线性缩放：base * s（s=10或1）。
    ScaledLinear(i64),
    /// 随coord_scale平方缩放：(radius * s)^2。
    ScaledSquared(i64),
    /// 随coord_scale反比例缩放：base / s。
    ScaledInverse(i64),
}

impl DefaultValue {
    pub const fn resolve(self, coord_scale: u8) -> i64 {
        let scale: i64 = if coord_scale == 10 { 10 } else { 1 };
        match self {
            Self::Fixed(value) => value,
            Self::ScaledLinear(base) => base * scale,
            Self::ScaledSquared(radius) => (radius * scale) * (radius * scale),
            Self::ScaledInverse(base) => base / scale,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Parameter {
    pub name: &'static str,
    pub group: &'static str,
    pub title: &'static str,
    pub description: &'static str,
    pub kind: ParameterKind,
    pub min: i64,
    pub max: i64,
    pub default: DefaultValue,
}

impl Parameter {
    const fn boolean(
        name: &'static str,
        group: &'static str,
        default: bool,
        title: &'static str,
        description: &'static str,
    ) -> Self {
        Self {
            name,
            group,
            title,
            description,
            kind: ParameterKind::Bool,
            min: 0,
            max: 1,
            default: DefaultValue::Fixed(if default { 1 } else { 0 }),
        }
    }

    const fn u8(
        name: &'static str,
        group: &'static str,
        max: i64,
        default: i64,
        title: &'static str,
        description: &'static str,
    ) -> Self {
        Self {
            name,
            group,
            title,
            description,
            kind: ParameterKind::U8,
            min: 0,
            max,
            default: DefaultValue::Fixed(default),
        }
    }

    const fn u16(
        name: &'static str,
        group: &'static str,
        default: i64,
        title: &'static str,
        description: &'static str,
    ) -> Self {
        Self {
            name,
            group,
            title,
            description,
            kind: ParameterKind::U16,
            min: 0,
            max: U16_MAX,
            default: DefaultValue::Fixed(default),
        }
    }

    const fn s16(
        name: &'static str,
        group: &'static str,
        default: i64,
        title: &'static str,
        description: &'static str,
    ) -> Self {
        Self {
            name,
            group,
            title,
            description,
            kind: ParameterKind::S16,
            min: S16_MIN,
            max: S16_MAX,
            default: DefaultValue::Fixed(default),
        }
    }

    const fn s32(
        name: &'static str,
        group: &'static str,
        default: DefaultValue,
        title: &'static str,
        description: &'static str,
    ) -> Self {
        Self {
            name,
            group,
            title,
            description,
            kind: ParameterKind::S32,
            min: S32_MIN,
            max: S32_MAX,
            default,
        }
    }

    pub const fn driver_default(&self, coord_scale: u8) -> i64 {
        self.default.resolve(coord_scale)
    }

    pub fn matches_query(&self, query: &str) -> bool {
        let needle = query.trim();
        if needle.is_empty() {
            return true;
        }
        let needle = needle.to_lowercase();
        self.name.to_lowercase().contains(&needle)
            || self.title.to_lowercase().contains(&needle)
            || self.group.to_lowercase().contains(&needle)
            || self.description.to_lowercase().contains(&needle)
    }

    pub const fn spin_steps(&self) -> (f64, f64) {
        match self.kind {
            ParameterKind::Bool => (1.0, 1.0),
            ParameterKind::U8 => {
                if self.max <= 10 {
                    (1.0, 1.0)
                } else {
                    (1.0, 10.0)
                }
            }
            ParameterKind::U16 | ParameterKind::S16 => (1.0, 50.0),
            ParameterKind::S32 => (1.0, 500.0),
        }
    }
}

macro_rules! boolean {
    ($name:literal, $group:literal, $default:literal, $title:literal, $description:literal) => {
        Parameter::boolean($name, $group, $default, $title, $description)
    };
}

macro_rules! u8_max {
    ($name:literal, $group:literal, $max:literal, $default:literal, $title:literal, $description:literal) => {
        Parameter::u8($name, $group, $max, $default, $title, $description)
    };
}

macro_rules! u8_full {
    ($name:literal, $group:literal, $default:literal, $title:literal, $description:literal) => {
        Parameter::u8($name, $group, U8_MAX, $default, $title, $description)
    };
}

macro_rules! u16_full {
    ($name:literal, $group:literal, $default:literal, $title:literal, $description:literal) => {
        Parameter::u16($name, $group, $default, $title, $description)
    };
}

macro_rules! s16_full {
    ($name:literal, $group:literal, $default:literal, $title:literal, $description:literal) => {
        Parameter::s16($name, $group, $default, $title, $description)
    };
}

macro_rules! s32_full {
    ($name:literal, $group:literal, $default:literal, $title:literal, $description:literal) => {
        Parameter::s32(
            $name,
            $group,
            DefaultValue::Fixed($default),
            $title,
            $description,
        )
    };
}

macro_rules! s32_scaled {
    ($name:literal, $group:literal, $default:expr, $title:literal, $description:literal) => {
        Parameter::s32($name, $group, $default, $title, $description)
    };
}

pub const PARAMETERS: &[Parameter] = &[
    // 基线
    u8_max!(
        "baseline_mode",
        "基线",
        2,
        2,
        "基线模式",
        "控制基线扣除策略。0=减去固定基线（0x7FFE）；1=逐格自适应跟踪基线，超过门限后冻结该格；2=先执行共模滤波再做自适应门限判定，适合USB或充电器接地耦合场景。"
    ),
    boolean!(
        "baseline_fw_finger",
        "基线",
        true,
        "信任固件手指标志",
        "自适应基线（模式1或2）下，是否根据固件上报的手指标志区分有/无触摸状态。开启后无触摸时快速收敛基线并释放漂移格；关闭后每帧均按有触摸处理。"
    ),
    s16_full!(
        "baseline_gate",
        "基线",
        305,
        "自适应基线门限",
        "自适应基线模式下，信号高于基线超过此值时视为有效触摸并冻结该格基线；低于此值时输出归零并继续缓慢跟踪基线。同时用作质心计算中的软门限偏移。"
    ),
    // 共模滤波
    boolean!(
        "cmf_enabled",
        "共模滤波",
        true,
        "启用共模滤波",
        "开启后按行或按列统计安静像素均值并扣除，用于消除充电器或接地不良引入的条带状共模干扰。"
    ),
    u8_max!(
        "cmf_mode",
        "共模滤波",
        3,
        3,
        "共模滤波方向",
        "按位掩码控制滤波轴向（bit 0=行，bit 1=列）：0=不处理，1=仅按行，2=仅按列，3=先行后列双向滤波。"
    ),
    s16_full!(
        "cmf_exclusion",
        "共模滤波",
        250,
        "共模滤波排除阈值",
        "计算单行或单列共模偏移均值时，绝对值大于等于此值的像素不参与统计，避免真实触摸信号拉偏背景均值。"
    ),
    s16_full!(
        "cmf_max_correction",
        "共模滤波",
        500,
        "共模最大校正幅度",
        "限制单行或单列共模偏移校正量的上下限（±此值），防止异常帧导致过度扣除。"
    ),
    // 时间滤波
    boolean!(
        "iir_enabled",
        "时间滤波",
        false,
        "启用时域IIR滤波",
        "开启逐像素指数衰减时域滤波以压低低幅闪烁噪声；高于动态门限的像素直接旁路，不衰减真实触摸信号。"
    ),
    u16_full!(
        "iir_decay_weight",
        "时间滤波",
        200,
        "当前帧混合权重",
        "低信号像素与历史帧的混合权重（有效范围0..=256，超出按256处理；256表示仅取当前帧不做混合，值越小历史平滑越强）。"
    ),
    u16_full!(
        "iir_decay_step",
        "时间滤波",
        80,
        "每帧衰减步长",
        "混合后每帧额外减去的固定信号量（下限截断到0），用于加速残余噪声回落。"
    ),
    s16_full!(
        "iir_noise_floor",
        "时间滤波",
        5,
        "噪声底限",
        "经IIR滤波与步长衰减后仍低于此值的像素直接清零。"
    ),
    s16_full!(
        "iir_gate_floor",
        "时间滤波",
        200,
        "旁路动态门限下限",
        "IIR旁路动态门限的最低保障值；像素信号大于等于动态门限时直接透传，不经过滤波衰减。"
    ),
    u8_full!(
        "iir_gate_ratio_q8",
        "时间滤波",
        26,
        "旁路动态门限比例（Q8）",
        "按整帧最大信号幅值计算动态门限的比例因子（公式：max_sig × ratio / 256，再与门限下限取较大值；26约等于10%）。"
    ),
    // 检测
    s16_full!(
        "macro_threshold",
        "检测",
        280,
        "连通域种子阈值",
        "8连通区域搜索的最低像素信号阈值；信号大于等于此值的相邻像素聚合成一个宏区域（macro zone）。"
    ),
    s16_full!(
        "peak_threshold",
        "检测",
        280,
        "峰值最小信号",
        "局部极大值被接受为触摸峰值候选所需的最低信号强度，同时决定区域扩展阈值（约取峰值与该阈值较小值的一半）。"
    ),
    s16_full!(
        "peak_edge_threshold",
        "检测",
        300,
        "近边缘峰值阈值",
        "第1列、倒数第2列与最后一行使用的峰值阈值下限（实际取与peak_threshold的较大值；设0时等同于peak_threshold）。"
    ),
    s16_full!(
        "peak_drift_limit",
        "检测",
        1000,
        "按压漂移检测基准",
        "用于识别平坦整行信号抬升（压力漂移）的参考上限：峰值落在基准的3/8..=3/4且行梯度偏低时丢弃；设0时回退到peak_threshold（该检测不触发）。"
    ),
    u8_max!(
        "peak_merge_radius",
        "检测",
        5,
        5,
        "近距峰值合并半径",
        "同一宏区域内两个峰值切比雪夫距离不超过此网格格数且中间谷值较浅或呈宽平双峰时，丢弃较弱峰值，避免拇指分裂成两点；设0关闭。"
    ),
    u8_full!(
        "min_area",
        "检测",
        2,
        "内部最小区域面积",
        "非屏幕边缘上的峰值所在宏区域至少需包含的网格像素数，用于过滤单点脉冲干扰。"
    ),
    u16_full!(
        "iso_nbr_ratio_q8",
        "检测",
        8,
        "孤立尖峰邻域比（Q8）",
        "要求峰值8邻域信号之和满足 nbr_sum × 256 >= peak × 此值，否则按孤立尖峰丢弃（8约3%，128表示邻域之和需达到峰值一半）。"
    ),
    u8_full!(
        "edge_min_area",
        "检测",
        1,
        "边缘最小区域面积",
        "位于最外圈边界（首/末行或首/末列）的峰值所需最小宏区域像素数；1允许单格边缘触发，2要求至少有一个相邻有效像素。"
    ),
    // 手掌
    boolean!(
        "palm_enabled",
        "手掌",
        true,
        "启用手掌拒识",
        "开启后按面积、总信号、信号密度和长宽比（>=4:1）四条规则标记手掌区域（多指并拢时通过独立高信号核心豁免）。"
    ),
    boolean!(
        "palm_zone_scan",
        "手掌",
        false,
        "手掌区域内继续扫描峰值",
        "开启后仍会在被标记为手掌的宏区域内搜索局部峰值，以便识别紧贴掌根的指尖；通常需配合palm_contact_area使用。"
    ),
    u16_full!(
        "palm_contact_area",
        "手掌",
        0,
        "单触点手掌面积上限",
        "区域扩展后单个触点面积大于等于此像素数时直接丢弃，用于逐触点区分指尖与掌根；设0关闭此项检查。"
    ),
    u8_full!(
        "palm_area_threshold",
        "手掌",
        50,
        "手掌区域面积阈值",
        "规则1：宏区域包含的网格像素数大于等于此值时标记为手掌。"
    ),
    s32_full!(
        "palm_signal_threshold",
        "手掌",
        80000,
        "手掌区域总信号阈值",
        "规则2：宏区域内正向信号总和大于等于此值时标记为手掌。"
    ),
    s16_full!(
        "palm_density_low",
        "手掌",
        400,
        "手掌低密度阈值",
        "规则3：宏区域面积>=20且平均像素信号（signal_sum / area）低于此值时标记为手掌（需高于macro_threshold才会生效）。"
    ),
    // 手掌区域
    boolean!(
        "hand_enabled",
        "手掌区域",
        true,
        "启用手部区域记忆与取消",
        "记录手掌出现过的网格区域，抑制区域内新峰值，并上报MT_TOOL_PALM取消落入手部区域的已上报触点，避免落掌产生误点击。"
    ),
    u8_max!(
        "hand_margin",
        "手掌区域",
        8,
        2,
        "手部掩码外扩边距",
        "在手掌或手部区域外围向四周扩张的网格格数（每格约4.4 mm，最大8格约3.5 cm）。"
    ),
    u8_max!(
        "hand_hold_frames",
        "手掌区域",
        120,
        36,
        "手部区域保持帧数",
        "手掌离开后对应网格仍维持手部抑制状态的帧数（120 Hz下36帧约300 ms，120帧约1 s）。"
    ),
    u8_max!(
        "hand_land_frames",
        "手掌区域",
        60,
        12,
        "落掌判定时间窗口",
        "静默后首次检测到手掌时的落掌时间窗（单位：帧，12帧约100 ms）；窗口内手掌附近的新触点归为同一只手取消，已稳定按住的手指不受影响。"
    ),
    u8_max!(
        "hand_land_dist",
        "手掌区域",
        60,
        25,
        "落掌周边抑制距离",
        "落掌时间窗内，距手掌包围盒切比雪夫距离不超过此网格格数的周边区域均归入同一只手（25格约11 cm）。"
    ),
    // 输出
    boolean!(
        "pressure_enabled",
        "输出",
        false,
        "上报压力与接触面积",
        "开启后向输入子系统上报ABS_MT_PRESSURE与ABS_MT_TOUCH_MAJOR（需内核命令行未设置disable_pressure=1）。"
    ),
    // 边缘补偿
    boolean!(
        "edge_comp_enabled",
        "边缘补偿",
        true,
        "启用边缘补偿",
        "边缘补偿总开关，同时控制最外两圈像素的信号增强与边缘质心外推/拉伸补偿。"
    ),
    s16_full!(
        "edge_boost_pct",
        "边缘补偿",
        50,
        "边缘信号增强百分比",
        "最外圈行/列像素信号按此百分比放大，次外圈按一半放大，四角在两个轴向各放大一次；<=0时不增强。"
    ),
    s16_full!(
        "edge_push_q8",
        "边缘补偿",
        128,
        "边缘最大外推量（Q8.8）",
        "边缘补偿模式0下，触点贴近边界时的最大外推距离（Q8.8网格单位，256=1格，128=0.5格）。"
    ),
    s16_full!(
        "edge_blend_q8",
        "边缘补偿",
        512,
        "边缘外推过渡宽度（Q8.8）",
        "边缘补偿模式0下，外推量从边界线性衰减到0的距离范围（Q8.8网格单位，512=2格）。"
    ),
    u8_max!(
        "edge_comp_mode",
        "边缘补偿",
        1,
        0,
        "边缘坐标补偿模式",
        "0=对边缘触点按edge_push_q8与edge_blend_q8线性外推；1=将最外1格坐标按拉伸曲线映射到物理边缘（距边0.5格内直接贴边）。"
    ),
    u8_max!(
        "edge_peak_mode",
        "边缘补偿",
        1,
        0,
        "边缘弱峰过滤模式",
        "丢弃弱于基准5/8的边缘峰值：0=四条边分别与该边最强峰值比较；1=仅左右最外两列与该列最强像素比较。"
    ),
    boolean!(
        "zone_split",
        "边缘补偿",
        true,
        "多峰区域软分割",
        "开启后对包含多个峰值的合并区域使用高斯混合权重软分割，减少相邻双指互拉或跳动；关闭后回退到单峰洪泛与3×3局部质心。"
    ),
    // 跟踪
    s32_scaled!(
        "track_dist2_max",
        "跟踪",
        DefaultValue::ScaledSquared(115),
        "最大匹配距离平方",
        "帧间将新检测点关联到已有轨迹的最大距离平方（输出坐标单位²，随coord_scale缩放；默认约对应115像素半径）。"
    ),
    u8_full!(
        "track_lost_frames",
        "跟踪",
        3,
        "丢失保持帧数",
        "已有轨迹连续未匹配到检测点时，在释放抬起前继续等待的帧数，用于桥接短暂信号跌落。"
    ),
    u8_full!(
        "track_fw_lost_frames",
        "跟踪",
        1,
        "固件无手指时保持帧数",
        "自适应基线且信任固件标志时，若固件报告整屏无手指，使用此值与track_lost_frames的较小值作为等待帧数，加快抬手释放。"
    ),
    u8_full!(
        "debounce_base",
        "跟踪",
        2,
        "新触点防抖帧数",
        "新建轨迹在首次向上层上报前需要连续确认的帧数，用于过滤单帧杂点。"
    ),
    boolean!(
        "ghost_row_filter",
        "跟踪",
        false,
        "同行鬼点过滤",
        "开启后当屏上有2~3个触点时，若新建触点与另一触点在同一传感器行且信号不足对方一半，则暂不建轨，用于抑制充电器耦合鬼点。"
    ),
    s32_full!(
        "debounce_strong",
        "跟踪",
        3000,
        "强信号即时上报阈值",
        "新触点总信号达到此值时跳过debounce_base立即上报（紧邻已有手指时除外，且仍受首次触摸防抖约束）；设0关闭。"
    ),
    s32_full!(
        "track_min_signal",
        "跟踪",
        1500,
        "起触最小总信号",
        "新建轨迹所需的最低触点总信号（signal_sum），低于此值的微弱触点不会创建新轨迹；设0不限制。"
    ),
    boolean!(
        "track_smoothing",
        "跟踪",
        false,
        "固定比例位置平滑",
        "旧版3:1固定比例坐标平滑（新位置=3/4旧+1/4新），会引入约3帧固定滞后；通常关闭并由One Euro坐标滤波替代。"
    ),
    boolean!(
        "track_active_guard",
        "跟踪",
        true,
        "起触前杂点保护",
        "在确认进入有效触摸状态（touch_active）之前，未匹配到的临时轨迹会立即清除而不等待丢失保持帧，防止静默期杂点泄漏。"
    ),
    u8_full!(
        "track_start_debounce",
        "跟踪",
        2,
        "起触状态确认帧数",
        "从无触摸状态进入稳定触摸状态（touch_active）所需的确认帧数，配合起触前杂点保护抑制误唤醒。"
    ),
    s32_full!(
        "track_jump_dist2",
        "跟踪",
        0,
        "跳变强制重按距离平方",
        "已有轨迹（age>=2）匹配距离平方超过此值时，判定为换指而非滑动，立即释放旧槽位并新建轨迹；设0关闭。"
    ),
    // 快速点击
    s32_scaled!(
        "track_tap_radius",
        "快速点击",
        DefaultValue::ScaledLinear(20),
        "锚点锁定半径",
        "新触点锁定在落指位置，直到移动超过此距离才开始跟随输出，避免轻点抬手漂移触发滚动（输出坐标单位，默认约2 mm；设0关闭）。"
    ),
    s32_scaled!(
        "track_tap_speed",
        "快速点击",
        DefaultValue::ScaledLinear(15),
        "单帧解锁速度阈值",
        "信号未明显衰减时，单帧位移达到此距离即刻解除锚点锁定，确保快速轻扫（flick）无延迟响应（输出坐标单位；设0关闭）。"
    ),
    s32_scaled!(
        "track_tap_hard",
        "快速点击",
        DefaultValue::ScaledLinear(22),
        "信号衰减期硬解锁半径",
        "当触点信号开始回落时（低于track_tap_fall%峰值），必须移动超过此半径才解除锚点锁定（实际不小于track_tap_radius）。"
    ),
    s32_full!(
        "track_tap_fall",
        "快速点击",
        50,
        "信号衰减判定百分比",
        "当前信号低于该触点历史峰值的此百分比（%）时视为正在抬手衰减，改用硬解锁半径抑制抬手漂移；设0关闭。"
    ),
    s32_full!(
        "track_tap_floor",
        "快速点击",
        35,
        "末段抬手极低信号百分比",
        "当前信号低于历史峰值的此百分比（%）时处于抬手最后1~2帧，仅当移动超过2倍硬解锁半径才解锁；设0关闭。"
    ),
    boolean!(
        "track_tap_snap",
        "快速点击",
        true,
        "解锁时滤波器瞬时对齐",
        "锚点锁定解除的瞬间，是否将One Euro滤波器的位置与速度直接对齐到当前真实触点，消除解锁后的追赶迟滞。"
    ),
    // 坐标滤波
    s32_full!(
        "track_filter_mincutoff",
        "坐标滤波",
        1000,
        "静止最小截止频率（mHz）",
        "速度接近零时的低通截止频率（单位：mHz，1000 = 1 Hz）。值越小慢速滑动越稳、延迟略增；设0关闭One Euro滤波。"
    ),
    s32_scaled!(
        "track_filter_beta",
        "坐标滤波",
        DefaultValue::ScaledInverse(30),
        "速度增益系数（mHz）",
        "随移动速度线性提高截止频率的斜率（cutoff = mincutoff + beta × speed，单位：mHz/(单位/秒)）。值越大快速滑动越跟手。"
    ),
    s32_full!(
        "track_filter_dcutoff",
        "坐标滤波",
        30000,
        "速度估计截止频率（mHz）",
        "对位置差分速度进行低通平滑的截止频率（单位：mHz，30000 = 30 Hz），用于抑制速度估计抖动。"
    ),
    // 控制器
    s32_full!(
        "idle_ms",
        "控制器",
        3000,
        "空闲休眠等待时间（ms）",
        "屏幕持续无触摸、无手掌且无触控笔活动达到此毫秒数后，通知触摸IC进入低功耗IDLE慢扫描模式；<=0表示永不主动进入IDLE。"
    ),
];

pub fn parameter_group(name: &str) -> Option<&'static ParameterGroup> {
    PARAMETER_GROUPS.iter().find(|group| group.name == name)
}

pub fn mode_label(name: &str, value: i64) -> Option<&'static str> {
    match (name, value) {
        ("baseline_mode", 0) => Some("固定基线"),
        ("baseline_mode", 1) => Some("自适应门限"),
        ("baseline_mode", 2) => Some("先共模滤波再自适应"),
        ("cmf_mode", 0) => Some("不处理"),
        ("cmf_mode", 1) => Some("仅按行"),
        ("cmf_mode", 2) => Some("仅按列"),
        ("cmf_mode", 3) => Some("先行后列"),
        ("edge_comp_mode", 0) => Some("线性外推"),
        ("edge_comp_mode", 1) => Some("外圈拉伸"),
        ("edge_peak_mode", 0) => Some("四边对各自最强峰"),
        ("edge_peak_mode", 1) => Some("左右边对列最强格"),
        _ => None,
    }
}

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

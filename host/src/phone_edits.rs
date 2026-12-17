//! Native Rust `RBF0` structural editors and custom app screen builders for the iFruit phone UI.
//!
//! - `patch_phone_launcher`: registers `to_app_custom` -> `app_custom` (`rage__StateResourceLoader`)
//!   -> `app_sandbox_main` (`StateUIObjectStreamedSceneHost`) with `exit_app`.
//! - `patch_homescreen`: adds:
//!   1. Built-in **Now Playing** media widget (`PAN_Custom_Card`) with `|<`, `||`/`>`, `>|`.
//!   2. Real round **App Tiles row** (`PAN_Custom_Tiles`) right under the 12 stock icons for
//!      `iFruit Store` and installed apps in `mods\ifruit\apps\`.
//! - `build_store_screen` & `build_client_app_screen`: separate full-screen `RBF0` layouts with
//!   unique root screen names so RAGE never collides cached binding tables across app switches.

use crate::media::MediaDisplay;
use crate::rbf::{RbfDoc, RbfNode};

pub const CUSTOM_STATE: &str = "app_custom";
pub const CUSTOM_FLOW_ENTRY: &str = "to_app_custom";
pub const SANDBOX_MAIN_SCENE: &str = "phone/app_sandbox/screens/app_sandbox_main";
pub const SANDBOX_ITEM_PREFAB: &str = "phone/app_sandbox/controls/list_item_labeled_button";
pub const SANDBOX_MAIN_STATE: &str = "app_sandbox_main";
pub const PHONE_HOST_PATH: &str =
    "MV_Phone.PAN_PhoneContainer.VB_PhoneScaler.PAN_PhoneContent.PAN_PhoneHost";

const SCENE_RES: &str = "UIObjectSceneStreamingDependencyResource";
const PREFAB_RES: &str = "rage__fwuiPrefabStreamingDependencyResource";
const ACCENT: &str = "COLOR_THEME_ACCENT_PRIMARY";
const BG_XDARK: &str = "COLOR_BACKGROUND_XDARK";
const GRAY_XDARK: &str = "COLOR_GRAY_XDARK";
const PURE_WHITE: &str = "COLOR_PURE_WHITE";
const TEXT_MED: &str = "COLOR_TEXT_LIGHT_EMPHASIS_MEDIUM";

const TILE_GLYPHS: &[&str] = &[
    "", // Native Store logo
    "APP_ICON_SOCIAL_MEDIA_SMALL",
    "APP_ICON_CRYPTO_SMALL",
    "APP_ICON_CONTACTS_SMALL",
];

// Invisible trailing-space markers (checked longest-first in `ev_hook.rs`) so `hook_rt`
// latches only our custom `UIText` nodes via `*(const char**)(ui_node + 0x190)`.
pub const MARKER_CARD_TITLE: &str = "  "; // 2
pub const MARKER_CARD_SUB: &str = "   "; // 3
pub const MARKER_APP_TRACK: &str = "    "; // 4
pub const MARKER_APP_SUB: &str = "     "; // 5
pub const MARKER_CARD_HEADER: &str = "      "; // 6
pub const MARKER_CARD_PLAY: &str = "       "; // 7

// `CELLPHONE` script event names.
pub const EV_NAME_CARD_FOCUS: &str = "IFRUIT_CARD_FOCUS";
pub const EV_NAME_CARD_PREV: &str = "PHONE_CARD_PREV";
pub const EV_NAME_CARD_PLAYPAUSE: &str = "PHONE_CARD_PLAYPAUSE";
pub const EV_NAME_CARD_NEXT: &str = "PHONE_CARD_NEXT";
pub const EV_NAME_APP_EXIT: &str = "IFRUIT_APP_EXIT";
pub const EV_NAME_STORE_NEXT: &str = "IFRUIT_STORE_NEXT";
pub const EV_NAME_TILE_FOCUS_0: &str = "IFRUIT_TILE_FOCUS_0";
pub const EV_NAME_TILE_FOCUS_1: &str = "IFRUIT_TILE_FOCUS_1";
pub const EV_NAME_TILE_FOCUS_2: &str = "IFRUIT_TILE_FOCUS_2";
pub const EV_NAME_TILE_FOCUS_3: &str = "IFRUIT_TILE_FOCUS_3";
pub const EV_NAME_STORE_TOGGLE_0: &str = "IFRUIT_STORE_TOGGLE_0";
pub const EV_NAME_STORE_TOGGLE_1: &str = "IFRUIT_STORE_TOGGLE_1";
pub const EV_NAME_STORE_TOGGLE_2: &str = "IFRUIT_STORE_TOGGLE_2";
pub const EV_NAME_STORE_TOGGLE_3: &str = "IFRUIT_STORE_TOGGLE_3";
pub const EV_NAME_CLIENT_ACT_0: &str = "IFRUIT_CLIENT_ACT_0";
pub const EV_NAME_CLIENT_ACT_1: &str = "IFRUIT_CLIENT_ACT_1";
pub const CLIENT_ACTIONS: [&str; crate::layout::MAX_ACTIONS] = [
    EV_NAME_CLIENT_ACT_0,
    EV_NAME_CLIENT_ACT_1,
    "IFRUIT_CLIENT_ACT_2",
    "IFRUIT_CLIENT_ACT_3",
    "IFRUIT_CLIENT_ACT_4",
    "IFRUIT_CLIENT_ACT_5",
    "IFRUIT_CLIENT_ACT_6",
    "IFRUIT_CLIENT_ACT_7",
    "IFRUIT_CLIENT_ACT_8",
    "IFRUIT_CLIENT_ACT_9",
    "IFRUIT_CLIENT_ACT_10",
    "IFRUIT_CLIENT_ACT_11",
];

/// Descriptor for a custom app tile shown in Row 4 of the HomeScreen grid.
#[derive(Debug, Clone)]
pub struct TileAppInfo {
    pub slug: String,
    pub short_label: String,
    pub glyph: &'static str,
    pub companion_layer: bool,
}

fn compute_hdr(children: &[RbfNode]) -> [u8; 6] {
    let nattr = children
        .iter()
        .filter(|c| matches!(c, RbfNode::Attr { atype: 0x60, .. }))
        .count() as u16;
    let le = nattr.to_le_bytes();
    [0, 0, 0, 0, le[0], le[1]]
}

fn el(name: &str, children: Vec<RbfNode>) -> RbfNode {
    let hdr = compute_hdr(&children);
    RbfNode::Element {
        name: name.to_string(),
        hdr,
        children,
    }
}

fn val(name: &str, text: &str) -> RbfNode {
    let mut bytes = text.as_bytes().to_vec();
    bytes.push(0);
    el(name, vec![RbfNode::Bytes(bytes)])
}

fn attr_str(name: &str, s: &str) -> RbfNode {
    let b = s.as_bytes();
    let mut raw = Vec::with_capacity(2 + b.len());
    raw.extend_from_slice(&(b.len() as u16).to_le_bytes());
    raw.extend_from_slice(b);
    RbfNode::Attr {
        name: name.to_string(),
        atype: 0x60,
        raw,
    }
}

fn attr_i64(name: &str, v: i64) -> RbfNode {
    RbfNode::Attr {
        name: name.to_string(),
        atype: 0x10,
        raw: v.to_le_bytes().to_vec(),
    }
}

fn attr_f64(name: &str, v: f64) -> RbfNode {
    RbfNode::Attr {
        name: name.to_string(),
        atype: 0x40,
        raw: v.to_le_bytes().to_vec(),
    }
}

fn attr_bool(name: &str, v: bool) -> RbfNode {
    RbfNode::Attr {
        name: name.to_string(),
        atype: if v { 0x20 } else { 0x30 },
        raw: Vec::new(),
    }
}

fn typed_el(name: &str, typ: &str, mut children: Vec<RbfNode>) -> RbfNode {
    children.insert(0, attr_str("type", typ));
    el(name, children)
}

fn item_typed(typ: &str, children: Vec<RbfNode>) -> RbfNode {
    typed_el("Item", typ, children)
}

fn node_text(node: &RbfNode) -> Option<&str> {
    let RbfNode::Element { children, .. } = node else {
        return None;
    };
    for c in children {
        if let RbfNode::Bytes(b) = c {
            let mut end = b.len();
            while end > 0 && b[end - 1] == 0 {
                end -= 1;
            }
            return std::str::from_utf8(&b[..end]).ok();
        }
    }
    None
}

fn node_attr_str<'a>(node: &'a RbfNode, attr_name: &str) -> Option<&'a str> {
    let RbfNode::Element { children, .. } = node else {
        return None;
    };
    for c in children {
        if let RbfNode::Attr {
            name,
            atype: 0x60,
            raw,
        } = c
        {
            if name == attr_name && raw.len() >= 2 {
                return std::str::from_utf8(&raw[2..]).ok();
            }
        }
    }
    None
}

fn has_child_text(node: &RbfNode, child_name: &str, expected: &str) -> bool {
    let RbfNode::Element { children, .. } = node else {
        return false;
    };
    children.iter().any(|c| match c {
        RbfNode::Element { name, .. } if name == child_name => node_text(c) == Some(expected),
        _ => false,
    })
}

fn find_item_mut<'a>(
    node: &'a mut RbfNode,
    child_name: &str,
    expected: &str,
) -> Option<&'a mut RbfNode> {
    if let RbfNode::Element { name, .. } = node {
        if name == "Item" && has_child_text(node, child_name, expected) {
            return Some(node);
        }
    }
    if let RbfNode::Element { children, .. } = node {
        for c in children.iter_mut() {
            if let Some(hit) = find_item_mut(c, child_name, expected) {
                return Some(hit);
            }
        }
    }
    None
}

fn find_doc_item_mut<'a>(
    doc: &'a mut RbfDoc,
    child_name: &str,
    expected: &str,
) -> Option<&'a mut RbfNode> {
    for c in doc.children.iter_mut() {
        if let Some(hit) = find_item_mut(c, child_name, expected) {
            return Some(hit);
        }
    }
    None
}

fn find_child_mut<'a>(node: &'a mut RbfNode, target: &str) -> Option<&'a mut RbfNode> {
    let RbfNode::Element { children, .. } = node else {
        return None;
    };
    children
        .iter_mut()
        .find(|c| matches!(c, RbfNode::Element { name, .. } if name == target))
}

fn find_nth_child_mut<'a>(
    node: &'a mut RbfNode,
    target: &str,
    nth: usize,
) -> Option<&'a mut RbfNode> {
    let RbfNode::Element { children, .. } = node else {
        return None;
    };
    children
        .iter_mut()
        .filter(|c| matches!(c, RbfNode::Element { name, .. } if name == target))
        .nth(nth)
}

fn set_node_text(node: &mut RbfNode, s: &str) -> bool {
    let RbfNode::Element { children, .. } = node else {
        return false;
    };
    let mut bytes = s.as_bytes().to_vec();
    bytes.push(0);
    for c in children.iter_mut() {
        if let RbfNode::Bytes(b) = c {
            *b = bytes;
            return true;
        }
    }
    children.push(RbfNode::Bytes(bytes));
    true
}

fn set_attr_raw(node: &mut RbfNode, attr_name: &str, raw_val: &[u8]) -> bool {
    let RbfNode::Element { children, .. } = node else {
        return false;
    };
    for c in children.iter_mut() {
        if let RbfNode::Attr { name, raw, .. } = c {
            if name == attr_name {
                *raw = raw_val.to_vec();
                return true;
            }
        }
    }
    false
}

fn set_attr_all_raw(node: &mut RbfNode, attr_name: &str, raw_val: &[u8]) {
    let RbfNode::Element { children, .. } = node else {
        return;
    };
    for c in children.iter_mut() {
        if let RbfNode::Attr { name, raw, .. } = c {
            if name == attr_name {
                *raw = raw_val.to_vec();
            }
        }
    }
}

fn drop_children(node: &mut RbfNode, names: &[&str]) {
    if let RbfNode::Element { children, hdr, .. } = node {
        children.retain(|c| match c {
            RbfNode::Element { name, .. } => !names.contains(&name.as_str()),
            _ => true,
        });
        *hdr = compute_hdr(children);
    }
}

fn drop_attr(node: &mut RbfNode, attr_name: &str) {
    if let RbfNode::Element { children, hdr, .. } = node {
        children.retain(|c| !matches!(c, RbfNode::Attr { name, .. } if name == attr_name));
        *hdr = compute_hdr(children);
    }
}

fn get_first_attr(node: &RbfNode, attr_name: &str) -> Option<RbfNode> {
    let RbfNode::Element { children, .. } = node else {
        return None;
    };
    children
        .iter()
        .find(|c| matches!(c, RbfNode::Attr { name, .. } if name == attr_name))
        .cloned()
}

fn find_behavior_mut<'a>(node: &'a mut RbfNode, beh_name: &str) -> Option<&'a mut RbfNode> {
    let bs = find_child_mut(node, "BehaviorSet")?;
    let behs = find_child_mut(bs, "Behaviors")?;
    let RbfNode::Element { children, .. } = behs else {
        return None;
    };
    children.iter_mut().find(|c| {
        matches!(c, RbfNode::Element { name, .. } if name == "Item")
            && has_child_text(c, "Name", beh_name)
    })
}

// ---- Exact `phonekit` RBF0 node builders ----

pub fn flow_link(key: &str, path: &[&str]) -> RbfNode {
    let elems: Vec<RbfNode> = path.iter().map(|p| val("Item", p)).collect();
    el(
        "Item",
        vec![
            attr_str("key", key),
            el("TargetPath", vec![el("pathElements", elems)]),
        ],
    )
}

pub fn flow_op(link: &str) -> RbfNode {
    el("FlowOp", vec![val("Link", link)])
}

pub fn script_event_op(hash_param: &str) -> RbfNode {
    el(
        "ScriptEventOp",
        vec![
            val("EventChannel", "CELLPHONE"),
            val("HashParameter", hash_param),
        ],
    )
}

fn loader_state(
    ident: &str,
    resources: &[(&str, &str)],
    links: Vec<RbfNode>,
    children: Vec<RbfNode>,
) -> RbfNode {
    let res_items: Vec<RbfNode> = resources
        .iter()
        .map(|(ty, nm)| typed_el("Item", ty, vec![val("Name", nm)]))
        .collect();
    el(
        "Item",
        vec![
            val("ID", ident),
            typed_el(
                "State",
                "rage__StateResourceLoader",
                vec![el("Resources", res_items)],
            ),
            el("LinkMap", links),
            el("Children", children),
        ],
    )
}

fn scene_state(ident: &str, scene: &str, links: Vec<RbfNode>) -> RbfNode {
    el(
        "Item",
        vec![
            val("ID", ident),
            typed_el(
                "State",
                "StateUIObjectStreamedSceneHost",
                vec![
                    val("ParentPath", PHONE_HOST_PATH),
                    el(
                        "TransitionModule",
                        vec![attr_bool("TryToHideOnSuspended", false)],
                    ),
                    val("SceneName", scene),
                ],
            ),
            el("LinkMap", links),
        ],
    )
}

fn live_hook_text_binding() -> RbfNode {
    el(
        "BindingSet",
        vec![el(
            "LinkRequests",
            vec![el(
                "Item",
                vec![
                    el(
                        "MemberPath",
                        vec![val("PathType", "PATH_LOCAL"), val("Path", "RawText")],
                    ),
                    el(
                        "BindingSetup",
                        vec![val("PathType", "PATH_LOCAL"), val("Path", "Alpha")],
                    ),
                    typed_el(
                        "Converter",
                        "rage__fwuiTimeStringValueConversion",
                        vec![
                            attr_bool("FullMilliseconds", false),
                            attr_bool("PrimaryUnitLeadingZero", true),
                        ],
                    ),
                ],
            )],
        )],
    )
}

fn lp(
    w: Option<f64>,
    h: Option<f64>,
    ha: &str,
    va: &str,
    margins: Option<(f64, f64, f64, f64)>,
) -> RbfNode {
    let mut kids = Vec::new();
    if let Some((l, t, r, b)) = margins {
        for (k, v) in [
            ("leftMargin", l),
            ("topMargin", t),
            ("rightMargin", r),
            ("bottomMargin", b),
        ] {
            if v != 0.0 {
                kids.push(attr_f64(k, v));
            }
        }
    }
    if let Some(wv) = w {
        kids.push(attr_f64("width", wv));
    }
    if let Some(hv) = h {
        kids.push(attr_f64("height", hv));
    }
    kids.push(val(
        "widthContentMode",
        if w.is_some() {
            "CONTENT_MODE_RAW"
        } else {
            "CONTENT_MODE_AUTO"
        },
    ));
    kids.push(val(
        "heightContentMode",
        if h.is_some() {
            "CONTENT_MODE_RAW"
        } else {
            "CONTENT_MODE_AUTO"
        },
    ));
    kids.push(val("horizontalAlignment", ha));
    kids.push(val("verticalAlignment", va));
    el("LayoutParams", kids)
}

fn lp_center(w: Option<f64>, h: Option<f64>, m: Option<(f64, f64, f64, f64)>) -> RbfNode {
    lp(w, h, "HALIGN_CENTER", "VALIGN_CENTER", m)
}

fn lp_fill(m: Option<(f64, f64, f64, f64)>) -> RbfNode {
    lp(None, None, "HALIGN_STRETCH", "VALIGN_STRETCH", m)
}

fn behaviors_set(behs: Vec<RbfNode>) -> RbfNode {
    el("BehaviorSet", vec![el("Behaviors", behs)])
}

fn focusable_beh() -> RbfNode {
    item_typed("uiScreenFocusableBehavior", vec![val("Name", "focusable")])
}

fn focus_event_beh(hash_param: &str) -> RbfNode {
    item_typed(
        "uiFocusedScriptEventBehavior",
        vec![
            val("Name", "focus"),
            val("EventChannel", "CELLPHONE"),
            val("HashParameter", hash_param),
        ],
    )
}

fn selectable_beh(hash_param: &str) -> RbfNode {
    item_typed(
        "uiScreenSelectableBehavior",
        vec![
            val("Name", "selectable"),
            val("Flags", "OP_TRIGGER_FLAGS_ON_SELECT"),
            script_event_op(hash_param),
            val("HintText", "IB_SELECT"),
            val("Message", "rage__fwuiInputMessageAccept"),
        ],
    )
}

fn selectable_flow_beh(link: &str) -> RbfNode {
    item_typed(
        "uiScreenSelectableBehavior",
        vec![
            val("Name", "selectable"),
            val("Flags", "OP_TRIGGER_FLAGS_ON_SELECT"),
            flow_op(link),
            val("HintText", "IB_SELECT"),
            val("Message", "rage__fwuiInputMessageAccept"),
        ],
    )
}

fn nav_beh(flags: Option<&str>) -> RbfNode {
    let mut kids = vec![val("Name", "navigable")];
    if let Some(f) = flags {
        kids.push(el("NavData", vec![val("Flags", f)]));
    }
    item_typed("uiScreenNavigationBehavior", kids)
}

fn home_grid_navigation(node: &mut RbfNode) {
    // When crossing navigation groups, pick the tile in the direction of
    // travel. Restoring a saved child here jumps to a different column.
    if let Some(flags) = find_behavior_mut(node, "navigable")
        .and_then(|n| find_child_mut(n, "NavData"))
        .and_then(|d| find_child_mut(d, "Flags"))
    {
        let mut words: Vec<_> = node_text(flags)
            .unwrap_or_default()
            .split_whitespace()
            .filter(|f| {
                !matches!(
                    *f,
                    "NAV_FLAGS_RESTORE_FOCUS_ON_NAVIGABLE_NAV"
                        | "NAV_FLAGS_NONE"
                        | "NAV_FLAGS_RAYCAST"
                        | "NAV_FLAGS_WRAPPING_Y"
                )
            })
            .collect();
        words.push("NAV_FLAGS_RAYCAST");
        let value = words.join(" ");
        set_node_text(flags, &value);
    }
}

fn marquee_beh() -> RbfNode {
    item_typed(
        "uiTextAutoscrollBehavior",
        vec![
            val("Name", "marquee"),
            val("InitialWaitTime", "MARQUEE_INITIAL_WAIT_TIME"),
            val("ReverseWaitTime", "MARQUEE_REVERSE_WAIT_TIME"),
            val("AccelerationTime", "MARQUEE_ACCELERATION_TIME"),
            val("DecelerationTime", "MARQUEE_DECELERATION_TIME"),
        ],
    )
}

fn focus_binding() -> RbfNode {
    el(
        "BindingSet",
        vec![el(
            "LinkRequests",
            vec![el(
                "Item",
                vec![
                    el(
                        "MemberPath",
                        vec![val("PathType", "PATH_LOCAL"), val("Path", "Visible")],
                    ),
                    el(
                        "BindingSetup",
                        vec![
                            val("PathType", "PATH_LOCAL"),
                            val("Path", "^.^.BehaviorSet.Behaviors.focusable.Focused"),
                        ],
                    ),
                ],
            )],
        )],
    )
}

fn ui_rect(
    name: &str,
    color: Option<&str>,
    style: Option<&str>,
    radius: Option<f64>,
    layout: RbfNode,
    binding: Option<RbfNode>,
) -> RbfNode {
    let mut kids = vec![layout];
    if let Some(b) = binding {
        kids.push(b);
    }
    if let Some(st) = style {
        kids.push(val("Style", st));
    }
    kids.push(val("Name", name));
    if let Some(c) = color {
        kids.push(val("Color", c));
    }
    if let Some(r) = radius {
        kids.push(el(
            "RadiusProperties",
            vec![attr_f64("RadiusX", r), attr_f64("RadiusY", r)],
        ));
    }
    item_typed("UIRectangle", kids)
}

#[allow(clippy::too_many_arguments)]
fn ui_label(
    name: &str,
    raw: &str,
    style: &str,
    layout: RbfNode,
    color: Option<&str>,
    size: Option<i64>,
    binding: Option<RbfNode>,
    behs: Vec<RbfNode>,
    halign: Option<&str>,
    ellipsis: bool,
) -> RbfNode {
    let mut kids = vec![layout];
    if !behs.is_empty() {
        kids.push(behaviors_set(behs));
    }
    if let Some(b) = binding {
        kids.push(b);
    }
    kids.push(val("RawText", raw));
    kids.push(val("Style", style));
    kids.push(val("Name", name));
    if let Some(ha) = halign {
        kids.push(val("HAlign", ha));
    }
    if ellipsis {
        kids.push(val("TruncationType", "ELLIPSIS"));
    }
    if let Some(c) = color {
        kids.push(val("Color", c));
    }
    if let Some(sz) = size {
        kids.push(attr_i64("PointSize", sz));
    }
    item_typed("UIText", kids)
}

fn ui_image(name: &str, tex: &str, layout: RbfNode, color: Option<&str>, flip: bool) -> RbfNode {
    let mut kids = vec![
        layout,
        typed_el("SpecializedLayoutParams", "rage__fwuiStretchParams", vec![]),
        val("Name", name),
    ];
    if let Some(c) = color {
        kids.push(val("Color", c));
    }
    if flip {
        kids.push(attr_bool("FlipHorizontal", true));
    }
    kids.push(val("TiledTextureId", tex));
    item_typed("UIImage", kids)
}

fn ui_panel(
    name: &str,
    children: Vec<RbfNode>,
    layout: RbfNode,
    behs: Vec<RbfNode>,
    binding: Option<RbfNode>,
) -> RbfNode {
    let mut kids = vec![layout];
    if !behs.is_empty() {
        kids.push(behaviors_set(behs));
    }
    if let Some(b) = binding {
        kids.push(b);
    }
    kids.push(val("Name", name));
    kids.push(el("Children", children));
    item_typed("rage__fwuiPanel", kids)
}

fn ui_stack(
    name: &str,
    children: Vec<RbfNode>,
    layout: RbfNode,
    horizontal: bool,
    padding: f64,
    behs: Vec<RbfNode>,
) -> RbfNode {
    let mut sp = vec![attr_f64("padding", padding)];
    if horizontal {
        sp.push(val("orientation", "PANEL_ORIENT_HORIZONTAL"));
    }
    let mut kids = vec![layout];
    if !behs.is_empty() {
        kids.push(behaviors_set(behs));
    }
    kids.push(typed_el(
        "SpecializedLayoutParams",
        "rage__StackPanelParams",
        sp,
    ));
    kids.push(val("Name", name));
    kids.push(el("Children", children));
    item_typed("rage__fwuiStackPanel", kids)
}

fn ui_button(
    ev_name: &str,
    text: &str,
    w: f64,
    h: f64,
    bg: &str,
    fg: &str,
    size: i64,
    radius: Option<f64>,
) -> RbfNode {
    let r = radius.unwrap_or(h / 2.0);
    let ring = ui_rect(
        "RECT_Focus",
        None,
        Some("WIDGET_FOCUS_ADORNMENT"),
        Some(r),
        lp_fill(None),
        Some(focus_binding()),
    );
    let inner = ui_panel(
        "PAN_Inner",
        vec![
            ui_rect(
                "RECT_Bg",
                Some(bg),
                None,
                Some((r - 8.0).max(0.0)),
                lp_fill(None),
                None,
            ),
            ui_label(
                "TXT_Label",
                text,
                "WIDGET_HEADER_TEXT",
                lp_center(None, None, None),
                Some(fg),
                Some(size),
                text.starts_with("IFRUIT_ROW_").then(live_hook_text_binding),
                vec![],
                None,
                true,
            ),
        ],
        lp_fill(Some((8.0, 8.0, 8.0, 8.0))),
        vec![],
        None,
    );
    ui_panel(
        &format!("BTN_{ev_name}"),
        vec![ring, inner],
        lp_center(Some(w), Some(h), None),
        vec![focusable_beh(), selectable_beh(ev_name)],
        None,
    )
}

// ---- 1. `phone_launcher` edit ----

pub fn patch_phone_launcher(doc: &mut RbfDoc) -> bool {
    let Some(home) = find_doc_item_mut(doc, "ID", "app_homescreen_view") else {
        return false;
    };

    let mut changed = false;

    if let Some(lm) = find_child_mut(home, "LinkMap") {
        if let RbfNode::Element { children, .. } = lm {
            let exists = children
                .iter()
                .any(|c| node_attr_str(c, "key") == Some(CUSTOM_FLOW_ENTRY));
            if !exists {
                children.push(flow_link(CUSTOM_FLOW_ENTRY, &[CUSTOM_STATE]));
                changed = true;
            }
        }
    }

    if let Some(ch) = find_child_mut(home, "Children") {
        if let RbfNode::Element { children, .. } = ch {
            let exists = children
                .iter()
                .any(|c| has_child_text(c, "ID", CUSTOM_STATE));
            if !exists {
                let main_scene = scene_state(
                    SANDBOX_MAIN_STATE,
                    SANDBOX_MAIN_SCENE,
                    vec![flow_link("exit_app", &["^", "^"])],
                );
                let loader = loader_state(
                    CUSTOM_STATE,
                    &[
                        (SCENE_RES, SANDBOX_MAIN_SCENE),
                        (PREFAB_RES, SANDBOX_ITEM_PREFAB),
                    ],
                    vec![flow_link("next", &[SANDBOX_MAIN_STATE])],
                    vec![main_scene],
                );
                children.push(loader);
                changed = true;
            }
        }
    }

    changed
}

pub fn has_custom_launcher_state(doc: &RbfDoc) -> bool {
    let Ok(bytes) = doc.serialize() else {
        return false;
    };
    bytes
        .windows(CUSTOM_STATE.len())
        .any(|w| w == CUSTOM_STATE.as_bytes())
}

// ---- 2. `homescreen_main` edit: Built-in `Now Playing` card + Custom App Tiles row ----

const CTL_B: f64 = 48.0;
const CTL_GAP: f64 = 6.0;
const CTL_COUNT: f64 = 3.0;
const CTL_W: f64 = CTL_COUNT * CTL_B + (CTL_COUNT - 1.0) * CTL_GAP; // 156.0

fn build_card_controls(initial_play_glyph: &str) -> RbfNode {
    let make_skip = |back: bool| -> RbfNode {
        let tri = ui_image(
            "IMG_CSkipTri",
            "audio_play",
            lp_center(Some(24.0), Some(24.0), None),
            Some(PURE_WHITE),
            back,
        );
        let bar = ui_rect(
            "RECT_CSkipBar",
            Some(PURE_WHITE),
            None,
            Some(2.0),
            lp_center(Some(4.0), Some(20.0), None),
            None,
        );
        let kids = if back { vec![bar, tri] } else { vec![tri, bar] };
        ui_stack(
            "STACK_CSkip",
            kids,
            lp_center(None, None, None),
            true,
            0.0,
            vec![],
        )
    };

    let make_btn = |idx: usize, ev: &str, inner_kids: Vec<RbfNode>| -> RbfNode {
        let mut kids = vec![
            ui_rect(
                "RECT_CCtlBg",
                Some(GRAY_XDARK),
                None,
                Some(CTL_B / 2.0),
                lp_fill(None),
                None,
            ),
            ui_rect(
                "RECT_CCtlHi",
                Some(ACCENT),
                None,
                Some(CTL_B / 2.0),
                lp_fill(None),
                Some(focus_binding()),
            ),
        ];
        kids.extend(inner_kids);
        ui_panel(
            &format!("BTN_CCtl{idx}"),
            kids,
            lp(
                Some(CTL_B),
                Some(CTL_B),
                "HALIGN_STRETCH",
                "VALIGN_CENTER",
                None,
            ),
            vec![
                focusable_beh(),
                focus_event_beh(EV_NAME_CARD_FOCUS),
                selectable_beh(ev),
            ],
            None,
        )
    };

    let txt_btn_glyph = |name: &str, s: &str, binding: Option<RbfNode>| -> RbfNode {
        ui_label(
            name,
            s,
            "WIDGET_HEADER_TEXT",
            lp_center(None, None, None),
            Some(PURE_WHITE),
            Some(26),
            binding,
            vec![],
            None,
            false,
        )
    };

    let tagged_play = format!("{MARKER_CARD_PLAY}{initial_play_glyph}{MARKER_CARD_PLAY}");
    let play_lbl = txt_btn_glyph(
        "TXT_CPlayGlyph",
        &tagged_play,
        Some(live_hook_text_binding()),
    );

    let row = ui_stack(
        "STACK_CCtl",
        vec![
            make_btn(0, EV_NAME_CARD_PREV, vec![make_skip(true)]),
            make_btn(1, EV_NAME_CARD_PLAYPAUSE, vec![play_lbl]),
            make_btn(2, EV_NAME_CARD_NEXT, vec![make_skip(false)]),
        ],
        lp(
            Some(CTL_W),
            Some(CTL_B),
            "HALIGN_STRETCH",
            "VALIGN_TOP",
            None,
        ),
        true,
        CTL_GAP,
        vec![nav_beh(Some(
            "NAV_FLAGS_WRAPPING_X NAV_FLAGS_RESTORE_FOCUS_ON_NAVIGABLE_NAV",
        ))],
    );

    ui_panel(
        "PAN_CCtl",
        vec![row],
        lp(
            Some(CTL_W),
            Some(CTL_B),
            "HALIGN_RIGHT",
            "VALIGN_BOTTOM",
            Some((0.0, 0.0, 56.0, 16.0)),
        ),
        vec![],
        None,
    )
}

// The phone grid supplies the viewport. Keep decoration out of the navigation
// tree and draw it behind the original controls, including the status bar.
fn vice_backdrop() -> RbfNode {
    const INK: &str = "COLOR_PURE_BLACK";
    const VIOLET: &str = "COLOR_PURPLE";
    const BLUE: &str = "COLOR_PHONE_OS_BLUE";
    const W: f64 = 904.;
    const BX: f64 = 24.;
    // The native clock and weather paint before the widget layer.
    let mut scene = vec![ui_rect("RECT_Night", Some(BG_XDARK), None, None,
        lp_fill(Some((0., 108., 0., 0.))), None)];
    let mut rect = |x: f64, y: f64, w: f64, h: f64, color: &str, radius: f64| {
        scene.push(ui_rect(&format!("RECT_Bay{}", scene.len()), Some(color), None,
            (radius > 0.).then_some(radius),
            lp(Some(w), Some(h), "HALIGN_LEFT", "VALIGN_BOTTOM",
                Some((x, 0., 0., y))), None));
    };
    // Ocean Drive at dusk. All dimensions are native layout units from the
    // bottom of the home plane, independent of the desktop resolution.
    rect(0., 0., W, 264., INK, 0.);
    rect(515., 46., 224., 224., ACCENT, 112.);
    for (y, h) in [(207., 4.), (185., 6.), (163., 8.), (141., 10.), (120., 13.)] {
        rect(512., y, 230., h, INK, 0.);
    }
    rect(510., 0., 234., 108., INK, 0.);
    // Alternating towers with lit rooflines and stepped crowns.
    for (i, (x, w, h)) in [
        (0., 78. + BX, 62.), (76. + BX, 66., 106.), (140. + BX, 69., 78.), (207. + BX, 52., 134.),
        (257. + BX, 78., 98.), (333. + BX, 94., 160.), (425. + BX, 51., 114.), (474. + BX, 57., 72.),
        (529. + BX, 42., 46.), (648. + BX, 60., 74.), (706. + BX, 50., 124.), (754. + BX, 62., 88.),
        (814. + BX, 42. + BX, 150.),
    ].into_iter().enumerate() {
        let c = [VIOLET, BLUE, ACCENT][i % 3];
        rect(x, 80., w, h, BG_XDARK, 0.);
        rect(x, 80. + h - 4., w, 4., c, 0.);
        if h > 115. {
            rect(x + 10., 80. + h, w - 20., 12., c, 0.);
            rect(x + w * 0.5, 92. + h, 4., 18., c, 0.);
        }
        for j in 0..3 {
            rect(x + 8., 80. + h - 16. - j as f64 * 10., w - 16., 3., c, 0.);
        }
    }
    rect(0., 75., W, 5., BLUE, 0.);
    for (x, color) in [
        (104. + BX, BLUE), (232. + BX, VIOLET), (376. + BX, BLUE),
        (601. + BX, ACCENT), (734. + BX, BLUE),
    ] {
        for (i, w) in [84., 46., 64., 22.].into_iter().enumerate() {
            rect(x - w * 0.5, 60. - i as f64 * 14., w, 5., color, 2.);
        }
    }
    // Leave room for the bottom stock row and the Store caption.
    rect(39. + BX, 272., 778., 188., INK, 54.);
    for (i, color) in [BLUE, VIOLET, ACCENT].into_iter().enumerate() {
        rect(332. + 82. * i as f64, 457., 76., 5., color, 2.);
    }
    // The widget occupies the middle grid column. Offset the art by the gutter
    // and reserve no extra space in the widget's auto-sized row.
    ui_panel("PAN_ViceBay", scene,
        lp(Some(W), Some(1556.), "HALIGN_CENTER", "VALIGN_TOP",
            Some((-88., -144., -88., -1412.))),
        vec![], None)
}

// A 104-unit native album mark. No focusable children or texture dependencies.
fn sunset_art() -> RbfNode {
    let mut parts = Vec::new();
    let mut shape = |x, y, w, h, color: &str, radius| {
        parts.push(ui_rect(
            &format!("RECT_Sunset{}", parts.len()),
            Some(color), None, Some(radius),
            lp(Some(w), Some(h), "HALIGN_LEFT", "VALIGN_TOP", Some((x, y, 0., 0.))),
            None,
        ));
    };
    const SKY: &str = "COLOR_PURE_BLACK";
    const BLUE: &str = "COLOR_PHONE_OS_BLUE";
    shape(0., 0., 104., 104., "COLOR_PURPLE", 22.);
    shape(4., 4., 96., 96., SKY, 19.);
    shape(15., 12., 74., 74., ACCENT, 37.);
    // Break the sun into increasingly wide bands towards the horizon.
    for (y, h) in [(37., 3.), (47., 4.), (56., 5.), (65., 6.)] {
        shape(12., y, 80., h, SKY, 0.);
    }
    shape(12., 72., 80., 16., SKY, 0.);
    for (x, y, w) in [(13., 52., 11.), (23., 42., 10.), (31., 59., 9.),
                       (60., 55., 10.), (69., 34., 10.), (78., 49., 13.)] {
        shape(x, y, w, 74. - y, SKY, 0.);
    }
    shape(72., 26., 3., 12., SKY, 0.);
    shape(10., 72., 84., 4., BLUE, 2.);
    shape(29., 80., 45., 4., ACCENT, 2.);
    shape(39., 88., 22., 3., BLUE, 1.);
    ui_panel("PAN_CArt", parts,
        lp(Some(104.), Some(104.), "HALIGN_LEFT", "VALIGN_CENTER", None),
        vec![], None)
}

fn build_card_content(media: &MediaDisplay) -> RbfNode {
    const TW: f64 = 592.;
    let art = sunset_art();

    let tagged_head = format!("{}{MARKER_CARD_HEADER}", media.header);
    let head = ui_label(
        "TXT_CApp",
        &tagged_head,
        "WIDGET_SUBHEADER_TEXT",
        lp(Some(TW), None, "HALIGN_LEFT", "VALIGN_TOP", None),
        Some(ACCENT),
        Some(23),
        Some(live_hook_text_binding()),
        vec![],
        None,
        true,
    );

    let tagged_title = format!("{}{MARKER_CARD_TITLE}", media.title);
    let title = ui_label(
        "TXT_CTitle",
        &tagged_title,
        "WIDGET_HEADER_TEXT",
        lp(Some(TW), None, "HALIGN_LEFT", "VALIGN_TOP", None),
        Some(PURE_WHITE),
        Some(32),
        Some(live_hook_text_binding()),
        vec![marquee_beh()],
        Some("LEFT"),
        false,
    );

    let tagged_sub = format!("{}{MARKER_CARD_SUB}", media.subtitle);
    let sub_txt = ui_label(
        "TXT_CSub",
        &tagged_sub,
        "WIDGET_SUBHEADER_TEXT",
        lp(
            Some(TW - CTL_W - 14.0),
            None,
            "HALIGN_LEFT",
            "VALIGN_CENTER",
            None,
        ),
        Some(TEXT_MED),
        Some(24),
        Some(live_hook_text_binding()),
        vec![marquee_beh()],
        Some("LEFT"),
        false,
    );
    let sub_row = ui_panel(
        "PAN_CSubRow",
        vec![sub_txt],
        lp(
            Some(TW),
            Some(CTL_B + 4.0),
            "HALIGN_LEFT",
            "VALIGN_TOP",
            None,
        ),
        vec![],
        None,
    );

    let info = ui_stack(
        "STACK_CInfo",
        vec![head, title, sub_row],
        lp(Some(TW), None, "HALIGN_LEFT", "VALIGN_CENTER", None),
        false,
        2.0,
        vec![],
    );

    ui_stack(
        "STACK_CRow",
        vec![art, info],
        lp(
            None,
            None,
            "HALIGN_STRETCH",
            "VALIGN_CENTER",
            Some((16.0, 8.0, 16.0, 8.0)),
        ),
        true,
        24.0,
        vec![],
    )
}

impl TileAppInfo {
    pub fn icon_marker(&self, idx: usize) -> String {
        format!("IFRUIT_HOUSE_{idx}")
    }

    pub fn caption(&self, idx: usize) -> String {
        format!("IFRUIT_SLOT_{idx}{}", " ".repeat(8 + idx))
    }
}

// The supplied iFruit silhouette uses a flat cut across the bowl, two lobes
// and a tapered leaf. Compose it from native shapes in the 128-unit tile.
fn store_icon() -> RbfNode {
    let mut parts = Vec::new();
    let mut shape = |x: f64, y: f64, w: f64, h: f64, color: &str, r: f64| {
        parts.push(ui_rect(
            &format!("RECT_Fruit{}", parts.len()),
            Some(color),
            None,
            (r > 0.0).then_some(r),
            lp(
                Some(w),
                Some(h),
                "HALIGN_LEFT",
                "VALIGN_TOP",
                Some((x, y, 0.0, 0.0)),
            ),
            None,
        ));
    };
    shape(0., 0., 128., 128., ACCENT, 64.);
    shape(22., 22., 84., 84., PURE_WHITE, 42.);
    shape(22., 22., 84., 42., ACCENT, 0.);
    // The top half of each lobe, separated from the bowl by a narrow gap.
    for i in 0..10 {
        let y = 2. * i as f64;
        let width = (19f64.powi(2) - (18. - y).powi(2)).sqrt();
        let inset = (2. * width - 29.).max(0.);
        shape(47. - width, 41. + y, 2. * width, 2.4, PURE_WHITE, 0.9);
        shape(
            80. - width + inset,
            41. + y,
            2. * width - inset,
            2.4,
            PURE_WHITE,
            0.9,
        );
    }
    for (i, (left, right)) in [
        (73., 93.),
        (65., 94.),
        (60., 94.),
        (55., 82.),
        (51., 76.),
        (48., 72.),
        (52., 69.),
        (58., 66.),
        (62., 65.),
    ]
    .into_iter()
    .enumerate()
    {
        shape(
            left,
            23. + i as f64 * 2.35,
            right - left,
            2.8,
            PURE_WHITE,
            1.3,
        );
    }
    ui_panel("PAN_iFruitLogo", parts, lp_fill(None), vec![], None)
}

// A native house and branching circuit mark for the Companion slot.
// Use the same non-focusable shapes as the Store so tile navigation stays intact.
fn home_assistant_icon(marker: &str) -> RbfNode {
    const BLUE: &str = "COLOR_PHONE_OS_BLUE";
    let mut parts = Vec::new();
    let mut rect = |x, y, w, h, color: &'static str, radius: f64| {
        parts.push(ui_rect(
            &format!("RECT_Home{}", parts.len()),
            Some(color),
            None,
            (radius > 0.).then_some(radius),
            lp(Some(w), Some(h), "HALIGN_LEFT", "VALIGN_TOP", Some((x, y, 0., 0.))),
            None,
        ));
    };
    rect(0., 0., 128., 128., BLUE, 64.);
    for n in 0..20 {
        let inset = n as f64 * 2.;
        rect(61. - inset, 18. + inset, 6. + inset * 2., 4., PURE_WHITE, 1.);
    }
    rect(23., 56., 82., 45., PURE_WHITE, 5.);
    rect(60., 46., 8., 56., BLUE, 0.);
    for n in 0..11 {
        let step = n as f64 * 2.;
        rect(39. + step, 64. + step, 9., 7., BLUE, 2.);
        rect(80. - step, 58. + step, 9., 7., BLUE, 2.);
    }
    for (x, y) in [(64., 45.), (42., 66.), (86., 60.)] {
        rect(x - 7., y - 7., 14., 14., BLUE, 7.);
    }
    parts.push(ui_label(
        "TXT_HouseAnchor", marker, "WIDGET_SUBHEADER_TEXT",
        lp_center(Some(1.), Some(1.), None), None, Some(1),
        Some(live_hook_text_binding()), vec![], None, false,
    ));
    ui_panel("PAN_HomeAssistant", parts, lp_fill(None), vec![], None)
}

fn build_custom_tiles_row(template_container: RbfNode, tiles: &[TileAppInfo]) -> RbfNode {
    const FOCUS_EVENTS: &[&str] = &[
        EV_NAME_TILE_FOCUS_0,
        EV_NAME_TILE_FOCUS_1,
        EV_NAME_TILE_FOCUS_2,
        EV_NAME_TILE_FOCUS_3,
    ];

    let mut items = Vec::new();
    for (idx, tile) in tiles.iter().take(4).enumerate() {
        let focus_ev = FOCUS_EVENTS[idx];
        // Like the transport buttons, keep the focus adornment directly under
        // the focusable panel. An extra disc panel breaks the relative path.
        let ring = ui_rect(
            &format!("RECT_TileHi{idx}"),
            Some(PURE_WHITE),
            None,
            Some(69.0),
            lp(
                Some(138.0),
                Some(138.0),
                "HALIGN_CENTER",
                "VALIGN_TOP",
                None,
            ),
            Some(focus_binding()),
        );
        let disc = ui_panel(
            &format!("PAN_TileDisc{idx}"),
            if idx == 0 {
                vec![store_icon()]
            } else {
                let mut layers = vec![
                    ui_rect(
                        &format!("RECT_TileBg{idx}"),
                        Some(BG_XDARK),
                        None,
                        Some(64.0),
                        lp_fill(None),
                        None,
                    ),
                    ui_image(
                        &format!("IMG_TileGlyph{idx}"),
                        tile.glyph,
                        lp_center(Some(64.0), Some(64.0), None),
                        Some(ACCENT),
                        false,
                    ),
                ];
                // The home screen is cached. Any app slot can become the
                // Companion when the Store compacts the enabled apps.
                if tile.companion_layer {
                    layers.push(home_assistant_icon(&tile.icon_marker(idx)));
                }
                layers
            },
            lp(
                Some(128.0),
                Some(128.0),
                "HALIGN_CENTER",
                "VALIGN_TOP",
                Some((0.0, 5.0, 0.0, 0.0)),
            ),
            vec![],
            None,
        );

        let caption = ui_label(
            &format!("TXT_TileCap{idx}"),
            &if idx == 0 {
                tile.short_label.clone()
            } else {
                format!("IFRUIT_CAP_{idx}")
            },
            "WIDGET_SUBHEADER_TEXT",
            lp(Some(144.0), None, "HALIGN_CENTER", "VALIGN_BOTTOM", None),
            Some(PURE_WHITE),
            Some(22),
            (idx != 0).then(live_hook_text_binding),
            vec![],
            Some("CENTER"),
            true,
        );

        // A separate clipped label keeps the binding marker out of the
        // centered caption's width and ellipsis calculation.
        let anchor = ui_label(
            &format!("TXT_TileAnchor{idx}"),
            &tile.caption(idx),
            "WIDGET_SUBHEADER_TEXT",
            lp_center(Some(1.0), Some(1.0), None),
            None,
            Some(1),
            Some(live_hook_text_binding()),
            vec![],
            None,
            false,
        );
        let tile_btn = ui_panel(
            &format!("BTN_CustomTile{idx}"),
            vec![ring, disc, caption, anchor],
            lp(Some(148.0), Some(166.0), "HALIGN_LEFT", "VALIGN_TOP", None),
            vec![
                focusable_beh(),
                focus_event_beh(focus_ev),
                selectable_flow_beh(CUSTOM_FLOW_ENTRY),
            ],
            None,
        );
        items.push(tile_btn);
    }

    let row_stack = ui_stack(
        "STACK_CustomTiles",
        items,
        lp(
            None,
            Some(168.0),
            "HALIGN_LEFT",
            "VALIGN_TOP",
            // The stock wrap panel reserves a fourth icon row. Move our
            // stack up one row while preserving the grid's measured height.
            Some((61.0, -214.0, 0.0, 218.0)),
        ),
        true,
        26.0,
        vec![nav_beh(Some("NAV_FLAGS_WRAPPING_X NAV_FLAGS_RAYCAST"))],
    );

    let mut box_node = template_container;
    if let Some(nm) = find_child_mut(&mut box_node, "Name") {
        set_node_text(nm, "PAN_Custom_Tiles");
    }
    drop_children(&mut box_node, &["BindingSet"]);
    if let Some(dep) = find_child_mut(&mut box_node, "DependencyLayoutParams") {
        set_attr_raw(dep, "row", &5i64.to_le_bytes());
    }
    if let Some(ch) = find_child_mut(&mut box_node, "Children") {
        if let RbfNode::Element { children, .. } = ch {
            *children = vec![row_stack];
        }
    }
    box_node
}

/// Builds the list of HomeScreen custom tiles: Tile 0 is always `iFruit Store`,
/// followed by up to 3 third-party apps (keep disabled slots for live re-enabling) discovered in `mods\ifruit\apps\`.
pub fn build_tile_descriptors(
    installed_apps: &[(String, String, String, bool)],
) -> Vec<TileAppInfo> {
    let companion_layer = installed_apps.iter().any(|a| a.0 == "ha_companion");
    let mut out = vec![TileAppInfo {
        companion_layer: false,
        slug: "ifruit_store".to_string(),
        short_label: "iFruit Store".to_string(),
        glyph: TILE_GLYPHS[0],
    }];
    let mut glyph_idx = 1usize;
    for (slug, name, _ver, _) in installed_apps
        .iter()
        .filter(|a| a.3)
        .chain(installed_apps.iter().filter(|a| !a.3))
    {
        if slug == "ifruit_store" || slug == "now_playing" {
            continue;
        }
        if out.len() >= 4 {
            break;
        }
        let glyph = TILE_GLYPHS[glyph_idx.min(TILE_GLYPHS.len() - 1)];
        glyph_idx += 1;
        out.push(TileAppInfo {
            companion_layer,
            slug: slug.clone(),
            short_label: name.chars().take(14).collect(),
            glyph,
        });
    }
    while out.len() < 4 {
        out.push(TileAppInfo {
            companion_layer,
            slug: String::new(),
            short_label: "App".into(),
            glyph: TILE_GLYPHS[out.len()],
        });
    }
    out
}

/// Injects the built-in `Now Playing` media card (row 3) and the round App Tiles row (row 5)
/// into `homescreen_main`, leaving all 12 stock app icons, `TXT_AppName`, and stock hotkeys intact.
pub fn patch_homescreen(doc: &mut RbfDoc, media: &MediaDisplay, tiles: &[TileAppInfo]) -> bool {
    if find_doc_item_mut(doc, "Name", "PAN_Custom_Card").is_some() {
        return false;
    }

    let Some(span_attr) = find_doc_item_mut(doc, "Name", "RECT_HomeScreenBG")
        .and_then(|n| find_child_mut(n, "DependencyLayoutParams"))
        .and_then(|d| get_first_attr(d, "rowSpan"))
    else {
        return false;
    };
    let mut row_span_2 = span_attr;
    if let RbfNode::Attr { raw, .. } = &mut row_span_2 {
        *raw = 2i64.to_le_bytes().to_vec();
    }

    let Some(cont_clone) = find_doc_item_mut(doc, "Name", "PAN_Widget_Container").cloned() else {
        return false;
    };
    let tiles_cont_clone = cont_clone.clone();
    let Some(mut widget_clone) = find_doc_item_mut(doc, "Name", "PRE_Hint_Widget").cloned() else {
        return false;
    };

    // Only the three transport buttons in `STACK_CCtl` are focusable,
    // preventing overlapping focus rectangles inside `PAN_Custom_Card`.
    if let Some(nm) = find_child_mut(&mut widget_clone, "Name") {
        set_node_text(nm, "PRE_Custom_Card");
    }
    drop_children(&mut widget_clone, &["BehaviorSet"]);

    let left_margin_template = find_child_mut(&mut widget_clone, "LayoutParams")
        .and_then(|lp_node| get_first_attr(lp_node, "leftMargin"));

    if let Some(lp_node) = find_child_mut(&mut widget_clone, "LayoutParams") {
        if let RbfNode::Element { children, .. } = lp_node {
            children.insert(0, attr_f64("topMargin", 6.0));
            children.insert(1, attr_f64("bottomMargin", 0.0));
        }
    }
    if let Some(sc) = find_item_mut(&mut widget_clone, "Name", "STACK_Content") {
        if let Some(slp) = find_child_mut(sc, "LayoutParams") {
            set_attr_all_raw(slp, "topMargin", &6.0f64.to_le_bytes());
            set_attr_all_raw(slp, "bottomMargin", &6.0f64.to_le_bytes());
        }
    }
    if let Some(pc) = find_item_mut(&mut widget_clone, "Name", "PAN_Container") {
        if let Some(ch) = find_child_mut(pc, "Children") {
            if let RbfNode::Element { children, .. } = ch {
                children.retain(|c| has_child_text(c, "Name", "RECT_Background"));
                // Preserve the native focus border around the inset panel.
                for (name, color, inset) in [
                    ("RECT_ViceRim", "COLOR_PURPLE", 6.),
                    ("RECT_ViceSurface", BG_XDARK, 10.),
                ] {
                    children.push(ui_rect(name, Some(color), None, Some(40. - inset),
                        lp_fill(Some((inset, inset, inset, inset))), None));
                }
                children.push(build_card_content(media));
            }
        }
    }

    let mut card_box = cont_clone;
    if let Some(nm) = find_child_mut(&mut card_box, "Name") {
        set_node_text(nm, "PAN_Custom_Card");
    }
    drop_children(&mut card_box, &["BindingSet"]);
    if let Some(dep) = find_child_mut(&mut card_box, "DependencyLayoutParams") {
        set_attr_raw(dep, "row", &3i64.to_le_bytes());
    }
    if let Some(ch) = find_child_mut(&mut card_box, "Children") {
        if let RbfNode::Element { children, .. } = ch {
            *children = vec![widget_clone, build_card_controls(media.play_glyph)];
        }
    }

    let tiles_box = build_custom_tiles_row(tiles_cont_clone, tiles);

    if let Some(grid) = find_doc_item_mut(doc, "Name", "GRD_HomeScreenContent") {
        if let Some(sp) = find_child_mut(grid, "SpecializedLayoutParams") {
            if let Some(rows) = find_child_mut(sp, "rows") {
                for auto_row in [3usize, 5usize] {
                    if let Some(r) = find_nth_child_mut(rows, "Item", auto_row) {
                        drop_attr(r, "size");
                        if let Some(ty) = find_child_mut(r, "type") {
                            set_node_text(ty, "SIZING_TYPE_AUTO");
                        }
                    }
                }
                for (r_idx, px) in [(1usize, 4.0f64), (7, 6.0), (8, 56.0), (9, 14.0)] {
                    if let Some(row) = find_nth_child_mut(rows, "Item", r_idx) {
                        set_attr_raw(row, "size", &px.to_le_bytes());
                    }
                }
            }
        }
        home_grid_navigation(grid);
        if let Some(RbfNode::Element { children, .. }) = find_child_mut(grid, "Children") {
            // Keep traversal order identical to visual order, including for
            // controllers that fall back to ordered navigation at group edges.
            let index = children
                .iter_mut()
                .position(|child| find_item_mut(child, "Name", "WPAN_AppList").is_some())
                .unwrap_or(children.len());
            children.insert(index, card_box);
            children.insert((index + 2).min(children.len()), tiles_box);
            if let Some(widget) = children.iter_mut().find(|n| has_child_text(n, "Name", "PAN_Widget_Container")) {
                if let Some(RbfNode::Element { children, .. }) = find_child_mut(widget, "Children") {
                    children.insert(0, vice_backdrop());
                }
            }
        }
    }

    if let Some(grd_name) = find_doc_item_mut(doc, "Name", "GRD_AppName") {
        if let Some(dep) = find_child_mut(grd_name, "DependencyLayoutParams") {
            set_attr_raw(dep, "row", &7i64.to_le_bytes());
            if let RbfNode::Element { children, .. } = dep {
                if !children
                    .iter()
                    .any(|c| matches!(c, RbfNode::Attr { name, .. } if name == "rowSpan"))
                {
                    children.push(row_span_2);
                }
            }
        }
        if let Some(sp) = find_child_mut(grd_name, "SpecializedLayoutParams") {
            if let Some(rows) = find_child_mut(sp, "rows") {
                if let Some(item) = find_child_mut(rows, "Item") {
                    set_attr_raw(item, "minSize", &64.0f64.to_le_bytes());
                }
            }
        }
    }

    if let Some(wpan) = find_doc_item_mut(doc, "Name", "WPAN_AppList") {
        home_grid_navigation(wpan);
        if let Some(lp_node) = find_child_mut(wpan, "LayoutParams") {
            // The fourth (empty) stock row previously overlapped the custom
            // buttons. Keep the two navigation rectangles disjoint.
            drop_attr(lp_node, "bottomMargin");
            drop_attr(lp_node, "topMargin");
            if let RbfNode::Element { children, .. } = lp_node {
                let mut top_m = left_margin_template.unwrap_or_else(|| attr_f64("topMargin", 12.0));
                if let RbfNode::Attr { name, raw, .. } = &mut top_m {
                    *name = "topMargin".to_string();
                    *raw = 12.0f64.to_le_bytes().to_vec();
                }
                children.insert(0, top_m);
                children.insert(1, attr_f64("bottomMargin", 218.));
            }
        }
    }

    true
}

// ---- 3. Dedicated `iFruit Store` Screen & Third-Party App Screen Builders ----

fn wrap_app_screen_shell(
    screen_root_name: &str,
    header_title: &str,
    rows: Vec<RbfNode>,
    theme: Option<&crate::layout::Theme>,
) -> RbfDoc {
    let grouped = theme.is_some();
    let grid_child = |attrs: Vec<RbfNode>| -> RbfNode {
        typed_el("DependencyLayoutParams", "rage__GridChildParams", attrs)
    };
    let rounded_32 = || -> RbfNode {
        el(
            "RadiusProperties",
            vec![attr_f64("RadiusX", 32.0), attr_f64("RadiusY", 32.0)],
        )
    };

    let sp_options = item_typed(
        "rage__fwuiStackPanel",
        vec![
            lp(None, None, "HALIGN_STRETCH", "VALIGN_TOP", None),
            behaviors_set(vec![
                item_typed(
                    "rage__fwuiDisplayObjectBehavior",
                    vec![val("SymbolName", "flash.display.Sprite")],
                ),
                nav_beh((!grouped).then_some("NAV_FLAGS_RESTORE_FOCUS_ON_NAVIGABLE_NAV")),
            ]),
            el("Children", rows),
            typed_el(
                "SpecializedLayoutParams",
                "rage__StackPanelParams",
                vec![attr_f64("padding", theme.map_or(14., |t| t.gap))],
            ),
            val("Name", "SP_Options"),
        ],
    );

    let sv_options = item_typed(
        "rage__fwuiScrollViewer",
        vec![
            lp(
                None,
                None,
                "HALIGN_STRETCH",
                "VALIGN_STRETCH",
                Some((0.0, 16.0, 0.0, 0.0)),
            ),
            behaviors_set(vec![nav_beh(None)]),
            typed_el(
                "SpecializedLayoutParams",
                "rage__ScrollViewerParams",
                vec![attr_bool("scrollHorizontally", false)],
            ),
            attr_i64("ScrollBoundryBegin", 1),
            attr_i64("ScrollBoundryEnd", 1),
            attr_bool("EnableMasking", true),
            val("MomentumType", "EASE_quadratic_EO"),
            val("MomentumDurationId", "LONG_SMOOTH"),
            grid_child(vec![attr_i64("row", 1)]),
            val("Name", "SV_Options"),
            el("Children", vec![sp_options]),
        ],
    );

    let grd_content = item_typed(
        "rage__fwuiGrid",
        vec![
            lp_fill(None),
            behaviors_set(vec![nav_beh(Some(
                "NAV_FLAGS_RAYCAST NAV_FLAGS_RESTORE_FOCUS_ON_NAVIGABLE_NAV",
            ))]),
            typed_el(
                "SpecializedLayoutParams",
                "rage__GridParams",
                vec![el(
                    "rows",
                    vec![
                        el("Item", vec![attr_f64("size", 96.0)]),
                        el("Item", vec![attr_f64("size", 1184.0)]),
                    ],
                )],
            ),
            val("Name", "GRD_Content"),
            el(
                "Children",
                vec![
                    item_typed(
                        "UIRectangle",
                        vec![
                            lp_fill(None),
                            grid_child(vec![attr_i64("rowSpan", 2)]),
                            val("Name", "RECT_Background"),
                            val("Color", theme.map_or(BG_XDARK, |t| t.background)),
                            rounded_32(),
                        ],
                    ),
                    item_typed(
                        "UIRectangle",
                        vec![
                            lp_fill(None),
                            val("Name", "RECT_Header"),
                            val("Color", theme.map_or(ACCENT, |t| t.header)),
                            rounded_32(),
                        ],
                    ),
                    ui_label(
                        "TXT_Header",
                        header_title,
                        if grouped {
                            "WIDGET_HEADER_TEXT"
                        } else {
                            "MENU_HEADER"
                        },
                        lp_center(None, None, None),
                        Some(theme.map_or(PURE_WHITE, |t| t.title)),
                        Some(if grouped { 40 } else { 44 }),
                        None,
                        vec![],
                        None,
                        false,
                    ),
                    sv_options,
                ],
            ),
        ],
    );

    let back_beh = item_typed(
        "uiScreenHotkeyBehavior",
        vec![
            val("Name", "back"),
            script_event_op(EV_NAME_APP_EXIT),
            flow_op("exit_app"),
            val("HintText", "IB_BACK"),
            val("Message", "rage__fwuiInputMessageBack"),
        ],
    );

    let scr = el(
        "UIScreen",
        vec![
            lp_fill(None),
            behaviors_set(vec![back_beh]),
            val("Name", screen_root_name),
            el("Children", vec![grd_content]),
            val("InputContextType", "PHONE"),
            el("Screen", vec![val("ID", "phone_app_sandbox_main")]),
        ],
    );

    RbfDoc {
        top: Some(1),
        children: vec![scr],
    }
}

fn build_status_banner(line1: &str, line2: &str) -> RbfNode {
    let tagged_1 = format!("{line1}{MARKER_APP_TRACK}");
    let tagged_2 = format!("{line2}{MARKER_APP_SUB}");
    ui_panel(
        "PAN_AppStatus",
        vec![
            ui_rect(
                "RECT_StatusBg",
                Some(GRAY_XDARK),
                None,
                Some(20.0),
                lp_fill(None),
                None,
            ),
            ui_stack(
                "STACK_StatusLabels",
                vec![
                    ui_label(
                        "TXT_AppLine1",
                        &tagged_1,
                        "WIDGET_HEADER_TEXT",
                        lp(Some(672.0), None, "HALIGN_LEFT", "VALIGN_TOP", None),
                        Some(PURE_WHITE),
                        Some(34),
                        Some(live_hook_text_binding()),
                        vec![marquee_beh()],
                        Some("LEFT"),
                        false,
                    ),
                    ui_label(
                        "TXT_AppLine2",
                        &tagged_2,
                        "WIDGET_SUBHEADER_TEXT",
                        lp(Some(672.0), None, "HALIGN_LEFT", "VALIGN_TOP", None),
                        Some(TEXT_MED),
                        Some(26),
                        Some(live_hook_text_binding()),
                        vec![marquee_beh()],
                        Some("LEFT"),
                        false,
                    ),
                ],
                lp(
                    Some(672.0),
                    None,
                    "HALIGN_CENTER",
                    "VALIGN_CENTER",
                    Some((24.0, 14.0, 24.0, 14.0)),
                ),
                false,
                6.0,
                vec![],
            ),
        ],
        lp(
            Some(720.0),
            Some(122.0),
            "HALIGN_CENTER",
            "VALIGN_TOP",
            None,
        ),
        vec![],
        None,
    )
}

// Keep the action in a fixed-width pill so even a long app title can
// never push the install/disable prompt off screen.
fn store_row(slot: usize, event: &str) -> RbfNode {
    let label = |field: usize, width: f64, size: i64, color: &str, center: bool| {
        ui_label(
            &format!("TXT_Store{slot}_{field}"),
            &format!("IFRUIT_ROW_{}", slot * 3 + field),
            "WIDGET_HEADER_TEXT",
            lp_center(Some(width), None, None),
            Some(color),
            Some(size),
            Some(live_hook_text_binding()),
            vec![],
            Some(if center { "CENTER" } else { "LEFT" }),
            true,
        )
    };
    let details = ui_stack(
        "STACK_AppDetails",
        vec![
            label(0, 445., 32, PURE_WHITE, false),
            label(1, 445., 23, TEXT_MED, false),
        ],
        lp(
            Some(445.),
            None,
            "HALIGN_LEFT",
            "VALIGN_CENTER",
            Some((32., 0., 0., 0.)),
        ),
        false,
        3.,
        vec![],
    );
    let pill = ui_panel(
        "PAN_Action",
        vec![
            ui_rect(
                "RECT_Action",
                Some(ACCENT),
                None,
                Some(28.),
                lp_fill(None),
                None,
            ),
            label(2, 164., 26, PURE_WHITE, true),
        ],
        lp(
            Some(176.),
            Some(56.),
            "HALIGN_RIGHT",
            "VALIGN_CENTER",
            Some((0., 0., 30., 0.)),
        ),
        vec![],
        None,
    );
    ui_panel(
        &format!("BTN_{event}"),
        vec![
            ui_rect(
                "RECT_Focus",
                None,
                Some("WIDGET_FOCUS_ADORNMENT"),
                Some(26.),
                lp_fill(None),
                Some(focus_binding()),
            ),
            ui_rect(
                "RECT_Card",
                Some(GRAY_XDARK),
                None,
                Some(20.),
                lp_fill(Some((6., 6., 6., 6.))),
                None,
            ),
            details,
            pill,
        ],
        lp_center(Some(720.), Some(114.), None),
        vec![focusable_beh(), selectable_beh(event)],
        None,
    )
}

/// Rows are bound on first render and updated in place on install or page change.
pub fn build_store_screen(
    seq: u32,
    headline: &str,
    detail: &str,
    labels: &[[String; 3]],
    paged: bool,
) -> RbfDoc {
    let events = [
        EV_NAME_STORE_TOGGLE_0,
        EV_NAME_STORE_TOGGLE_1,
        EV_NAME_STORE_TOGGLE_2,
        EV_NAME_STORE_TOGGLE_3,
    ];
    let section = |name: &str, text: &str, color: &str, size| {
        ui_label(
            name,
            text,
            "WIDGET_SUBHEADER_TEXT",
            lp(
                Some(720.),
                None,
                "HALIGN_CENTER",
                "VALIGN_TOP",
                Some((0., 12., 0., 0.)),
            ),
            Some(color),
            Some(size),
            None,
            vec![],
            Some("LEFT"),
            false,
        )
    };
    let mut rows = vec![
        section("TXT_Overview", "MY PHONE", ACCENT, 25),
        build_status_banner(headline, detail),
        section(
            "TXT_Apps",
            if labels.is_empty() {
                "GET STARTED"
            } else {
                "LOCAL APPS"
            },
            ACCENT,
            25,
        ),
    ];
    if labels.is_empty() {
        for (i, line) in [
            "1. Unzip an app you trust.",
            "2. Copy the app folder to mods\\ifruit\\apps.",
            "3. Reopen the Store and select Install.",
        ]
        .iter()
        .enumerate()
        {
            rows.push(section(&format!("TXT_Help{i}"), line, PURE_WHITE, 29));
        }
    }
    for (slot, event) in events.iter().take(labels.len()).enumerate() {
        rows.push(store_row(slot, event));
    }
    if paged {
        rows.push(ui_button(
            EV_NAME_STORE_NEXT,
            "Next page",
            720.,
            88.,
            ACCENT,
            PURE_WHITE,
            27,
            Some(24.),
        ));
    }
    rows.push(section(
        "TXT_Trust",
        "Only install apps you trust.",
        TEXT_MED,
        24,
    ));
    rows.push(section(
        "TXT_HelpFile",
        r"For help, see mods\ifruit\README.txt",
        TEXT_MED,
        23,
    ));
    wrap_app_screen_shell(
        &format!("SCRN_App_IfruitStore_{seq}"),
        "iFruit Store",
        rows,
        None,
    )
}

// A tiny covered label binds its immediate, non-focusable parent. The label
// keeps its unique marker so a recycled node cannot change an unrelated row.
fn indicator_panel(
    field: usize,
    kind: crate::layout::Indicator,
    layout: RbfNode,
    mut shapes: Vec<RbfNode>,
) -> RbfNode {
    let marker = kind.marker(field);
    shapes.insert(
        0,
        ui_label(
            "TXT_Indicator",
            &marker,
            "WIDGET_HEADER_TEXT",
            lp_center(Some(1.), Some(1.), None),
            Some(PURE_WHITE),
            Some(1),
            Some(live_hook_text_binding()),
            vec![],
            Some("CENTER"),
            true,
        ),
    );
    ui_panel(&format!("PAN_{marker}"), shapes, layout, vec![], None)
}

fn switch_track(field: usize, theme: &crate::layout::Theme) -> RbfNode {
    use crate::layout::Indicator;
    let mut parts = vec![
        ui_rect(
            "RECT_Rim",
            Some(theme.muted),
            None,
            Some(32.),
            lp_fill(None),
            None,
        ),
        ui_rect(
            "RECT_Track",
            Some(theme.background),
            None,
            Some(28.),
            lp_fill(Some((4., 4., 4., 4.))),
            None,
        ),
    ];
    for on in [false, true] {
        let mut shapes = Vec::new();
        if on {
            shapes.push(ui_rect(
                "RECT_On",
                Some(theme.accent),
                None,
                Some(32.),
                lp_fill(None),
                None,
            ));
        }
        let side = if on { "HALIGN_RIGHT" } else { "HALIGN_LEFT" };
        let margin = Some((8., 0., 8., 0.));
        shapes.push(ui_rect(
            "RECT_Thumb",
            Some(if on { theme.background } else { theme.muted }),
            None,
            Some(24.),
            lp(Some(48.), Some(48.), side, "VALIGN_CENTER", margin),
            None,
        ));
        parts.push(indicator_panel(
            field,
            Indicator::Power(on),
            lp_fill(None),
            shapes,
        ));
    }
    ui_panel(
        "PAN_Switch",
        parts,
        lp(
            Some(118.),
            Some(64.),
            "HALIGN_RIGHT",
            "VALIGN_CENTER",
            Some((0., 0., 30., 0.)),
        ),
        vec![],
        None,
    )
}

fn level_track(field: usize, theme: &crate::layout::Theme) -> RbfNode {
    let mut parts = Vec::new();
    for i in 0..10u8 {
        let pos = || {
            lp(
                Some(42.),
                Some(14.),
                "HALIGN_LEFT",
                "VALIGN_CENTER",
                Some((46. * f64::from(i), 0., 0., 0.)),
            )
        };
        parts.push(ui_rect(
            &format!("RECT_Base{i}"),
            Some(theme.surface),
            None,
            Some(7.),
            pos(),
            None,
        ));
        parts.push(indicator_panel(
            field,
            crate::layout::Indicator::Segment(i),
            pos(),
            vec![ui_rect(
                "RECT_Fill",
                Some(theme.accent),
                None,
                Some(7.),
                lp_fill(None),
                None,
            )],
        ));
    }
    ui_panel(
        "PAN_Level",
        parts,
        lp(
            Some(456.),
            Some(14.),
            "HALIGN_CENTER",
            "VALIGN_BOTTOM",
            Some((0., 0., 0., 8.)),
        ),
        vec![],
        None,
    )
}

/// Layouts reuse the same native labels, focus adornments and scroll viewer as the Store.
pub fn build_layout_screen(seq: u32, title: &str, layout: &crate::layout::Layout) -> RbfDoc {
    let theme = &layout.theme;
    let mut rows = Vec::new();
    if layout.screens.is_empty() {
        rows = layout_rows(layout, 0);
    } else {
        let selector = layout.pages.iter().map(Vec::len).sum();
        let mut offset = 0;
        let shared_next = layout.screens.iter().all(|s| s.auto_next);
        let next = || {
            let button = ui_button(
                CLIENT_ACTIONS[0], "Next page", 720., 76.,
                theme.surface, theme.text, 30, Some(theme.radius),
            );
            ui_stack(
                "SP_Next", vec![button], lp_center(Some(720.), None, None),
                true, 0., vec![nav_beh(None)],
            )
        };
        // Keep focus on the same navigation button when changing pages.
        if shared_next {
            rows.push(next());
        }
        let mut panels = Vec::new();
        for (index, screen) in layout.screens.iter().enumerate() {
            let mut controls = layout_rows(screen, offset);
            if screen.auto_next && !shared_next {
                controls.insert(0, next());
            }
            let stack = ui_stack(
                &format!("SP_Page{index}"), controls,
                lp(Some(720.), None, "HALIGN_CENTER", "VALIGN_TOP", None),
                false, theme.gap, vec![],
            );
            panels.push(indicator_panel(
                selector, crate::layout::Indicator::Page(index),
                lp(Some(720.), None, "HALIGN_CENTER", "VALIGN_TOP", None),
                vec![stack],
            ));
            offset += layout.pages[index].len();
        }
        rows.push(ui_panel("PAN_Pages", panels,
            lp(Some(720.), None, "HALIGN_CENTER", "VALIGN_TOP", None), vec![], None));
    }
    wrap_app_screen_shell(&format!("SCRN_App_Client_{seq}"), title, rows, Some(theme))
}

fn layout_rows(layout: &crate::layout::Layout, offset: usize) -> Vec<RbfNode> {
    use crate::layout::Row;
    let theme = &layout.theme;
    let mut rows = Vec::new();
    let mut field = offset;
    let mut action = 0;
    let first = usize::from(layout.auto_next);
    for &kind in &layout.rows {
        let marker = |i| format!("IFRUIT_ROW_{i}");
        let label = |i: usize, width: f64, size: i64, color: &str, align: &str| {
            ui_label(
                &format!("TXT_Field{i}"),
                &marker(i),
                "WIDGET_HEADER_TEXT",
                lp(
                    Some(width),
                    None,
                    if align == "LEFT" {
                        "HALIGN_LEFT"
                    } else {
                        "HALIGN_RIGHT"
                    },
                    "VALIGN_CENTER",
                    None,
                ),
                Some(color),
                Some(size),
                Some(live_hook_text_binding()),
                vec![],
                Some(align),
                true,
            )
        };
        // The column steps between navigables. Mixing bare focusables and
        // groups can leave the only grouped row owning all directional input.
        let row_group = |controls, padding| {
            ui_stack(
                &format!("SP_Controls{field}"),
                controls,
                lp_center(Some(720.), None, None),
                true,
                padding,
                vec![nav_beh(Some(
                    "NAV_FLAGS_WRAPPING_X NAV_FLAGS_RESTORE_FOCUS_ON_NAVIGABLE_NAV",
                ))],
            )
        };
        let button = |n: usize, text: &str, width: f64, size: i64| {
            let style = theme.buttons[action + n];
            ui_button(
                CLIENT_ACTIONS[first + action + n],
                text,
                width,
                96.,
                style.fill,
                style.text,
                size,
                Some(style.radius),
            )
        };
        let row = match kind {
            Row::Heading | Row::Text => {
                let heading = kind == Row::Heading;
                ui_panel(
                    &format!("PAN_Line{field}"),
                    vec![label(
                        field,
                        680.,
                        if heading { 38 } else { 30 },
                        if heading { theme.accent } else { theme.muted },
                        "LEFT",
                    )],
                    lp_center(Some(680.), Some(if heading { 58. } else { 46. }), None),
                    vec![],
                    None,
                )
            }
            Row::Button | Row::Primary => button(0, &marker(field), 720., 32),
            Row::Slider | Row::Range => {
                let key = |n, sign: &str| button(n, sign, 96., 40);
                let mut parts = vec![
                    label(field, 340., 32, theme.text, "LEFT"),
                    label(field + 1, 120., 34, theme.accent, "RIGHT"),
                ];
                if kind == Row::Range {
                    parts = vec![
                        ui_panel(
                            "PAN_Readout",
                            parts,
                            lp_fill(Some((0., 0., 0., 24.))),
                            vec![],
                            None,
                        ),
                        level_track(field + 1, theme),
                    ];
                }
                let value = ui_panel(
                    &format!("PAN_Value{field}"),
                    parts,
                    lp_center(Some(464.), Some(96.), None),
                    vec![],
                    None,
                );
                row_group(vec![key(0, "-"), value, key(1, "+")], 32.)
            }
            Row::Pair | Row::Trio | Row::Quad | Row::Stepper => {
                let key = |i, text: &str, width| {
                    button(i, text, width, if kind == Row::Quad { 26 } else { 32 })
                };
                let controls = if kind == Row::Stepper {
                    let temperature = layout.pages.iter().all(|page| {
                        page[field - offset].ends_with("°C") || page[field - offset].ends_with("°F")
                    });
                    let (minus, plus) = if temperature { ("-", "+") } else { ("<", ">") };
                    vec![
                        key(0, minus, 112.),
                        ui_label(
                            &format!("TXT_Field{field}"),
                            &marker(field),
                            "WIDGET_HEADER_TEXT",
                            lp_center(Some(480.), None, None),
                            Some(theme.text),
                            Some(29),
                            Some(live_hook_text_binding()),
                            vec![],
                            Some("CENTER"),
                            true,
                        ),
                        key(1, plus, 112.),
                    ]
                } else {
                    let n = kind.fields();
                    (0..n)
                        .map(|i| key(i, &marker(field + i), 728. / n as f64 - 8.))
                        .collect()
                };
                row_group(controls, 8.)
            }
            Row::Switch | Row::Toggle | Row::Action | Row::Metric | Row::Meter => {
                let style = if kind.actions() == 0 {
                    crate::layout::ButtonStyle {
                        fill: theme.surface,
                        text: theme.text,
                        radius: theme.radius,
                    }
                } else {
                    theme.buttons[action]
                };
                let mut children = Vec::new();
                let mut behaviors = Vec::new();
                if kind.actions() != 0 {
                    children.push(ui_rect(
                        "RECT_Focus",
                        None,
                        Some("WIDGET_FOCUS_ADORNMENT"),
                        Some(style.radius),
                        lp_fill(None),
                        Some(focus_binding()),
                    ));
                    behaviors = vec![focusable_beh(), selectable_beh(CLIENT_ACTIONS[first + action])];
                }
                children.push(ui_rect(
                    "RECT_Surface",
                    Some(style.fill),
                    None,
                    Some((style.radius - 6.).max(0.)),
                    lp_fill(Some((6., 6., 6., 6.))),
                    None,
                ));
                if kind == Row::Switch {
                    children.push(switch_track(field + 1, theme));
                    children.push(ui_panel(
                        "PAN_Fields",
                        vec![
                            label(field, 350., 32, style.text, "LEFT"),
                            label(field + 1, 160., 26, theme.accent, "RIGHT"),
                        ],
                        lp_fill(Some((32., 0., 166., 0.))),
                        vec![],
                        None,
                    ));
                } else if kind == Row::Toggle {
                    children.push(ui_panel(
                        "PAN_State",
                        vec![
                            ui_rect(
                                "RECT_Pill",
                                Some(theme.background),
                                None,
                                Some(30.),
                                lp_fill(None),
                                None,
                            ),
                            ui_label(
                                &format!("TXT_Field{}", field + 1),
                                &marker(field + 1),
                                "WIDGET_HEADER_TEXT",
                                lp_center(None, None, None),
                                Some(theme.accent),
                                Some(30),
                                Some(live_hook_text_binding()),
                                vec![],
                                Some("CENTER"),
                                true,
                            ),
                        ],
                        lp(
                            Some(162.),
                            Some(60.),
                            "HALIGN_RIGHT",
                            "VALIGN_CENTER",
                            Some((0., 0., 30., 0.)),
                        ),
                        vec![],
                        None,
                    ));
                    children.push(ui_panel(
                        "PAN_Name",
                        vec![label(field, 470., 34, style.text, "LEFT")],
                        lp_fill(Some((32., 0., 200., 0.))),
                        vec![],
                        None,
                    ));
                } else {
                    children.push(ui_panel(
                        "PAN_Fields",
                        vec![
                            label(field, 376., 30, style.text, "LEFT"),
                            label(
                                field + 1,
                                258.,
                                27,
                                if kind == Row::Metric {
                                    theme.muted
                                } else {
                                    theme.accent
                                },
                                "RIGHT",
                            ),
                        ],
                        lp_fill(Some((32., 0., 32., 0.))),
                        vec![],
                        None,
                    ));
                }
                ui_panel(
                    &format!("PAN_Row{field}"),
                    children,
                    lp_center(Some(720.), Some(110.), None),
                    behaviors,
                    None,
                )
            }
        };
        rows.push(if kind.actions() == 1 {
            row_group(vec![row], 0.)
        } else {
            row
        });
        field += kind.fields();
        action += kind.actions();
    }
    rows
}

/// Builds the full-screen UI for an installed out-of-process app (e.g. `hello`).
pub fn build_client_app_screen(build_seq: u32, app_name: &str, line1: &str, line2: &str) -> RbfDoc {
    let mut rows = Vec::new();
    rows.push(ui_label(
        "TXT_ClientSec",
        "APP STATUS",
        "WIDGET_SUBHEADER_TEXT",
        lp(
            Some(720.0),
            None,
            "HALIGN_CENTER",
            "VALIGN_TOP",
            Some((0.0, 12.0, 0.0, 0.0)),
        ),
        Some(ACCENT),
        Some(25),
        None,
        vec![],
        Some("LEFT"),
        true,
    ));
    rows.push(build_status_banner(line1, line2));

    rows.push(ui_button(
        EV_NAME_CLIENT_ACT_0,
        "Run action",
        720.0,
        94.0,
        ACCENT,
        PURE_WHITE,
        30,
        Some(24.0),
    ));
    rows.push(ui_button(
        EV_NAME_CLIENT_ACT_1,
        "Reset",
        720.0,
        90.0,
        GRAY_XDARK,
        PURE_WHITE,
        28,
        Some(22.0),
    ));

    let root_name = format!("SCRN_App_Client_{build_seq}");
    wrap_app_screen_shell(&root_name, app_name, rows, None)
}

pub fn summarize_launcher_tree(doc: &RbfDoc) -> String {
    fn visit(node: &RbfNode, ids: &mut Vec<String>, keys: &mut Vec<String>) {
        let RbfNode::Element { name, children, .. } = node else {
            return;
        };
        if name == "ID" && ids.len() < 24 {
            if let Some(t) = node_text(node) {
                let s = t.trim();
                if !s.is_empty() {
                    ids.push(s.to_string());
                }
            }
        }
        if let Some(k) = node_attr_str(node, "key") {
            if keys.len() < 24 && !keys.iter().any(|x| x == k) {
                keys.push(k.to_string());
            }
        }
        for c in children {
            visit(c, ids, keys);
        }
    }
    let mut ids = Vec::new();
    let mut keys = Vec::new();
    for c in &doc.children {
        visit(c, &mut ids, &mut keys);
    }
    format!("ids={ids:?} link_keys={keys:?}")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn home_navigation_uses_position_and_preserves_horizontal_wrap() {
        let mut grid = ui_panel(
            "WPAN_AppList",
            vec![],
            lp_fill(None),
            vec![nav_beh(Some(
                "NAV_FLAGS_WRAPPING_X NAV_FLAGS_RESTORE_FOCUS_ON_NAVIGABLE_NAV",
            ))],
            None,
        );
        home_grid_navigation(&mut grid);
        let flags = find_behavior_mut(&mut grid, "navigable")
            .and_then(|n| find_child_mut(n, "NavData"))
            .and_then(|n| find_child_mut(n, "Flags"))
            .unwrap();
        assert_eq!(
            node_text(flags),
            Some("NAV_FLAGS_WRAPPING_X NAV_FLAGS_RAYCAST")
        );
        let row = build_custom_tiles_row(
            ui_panel("Template", vec![], lp_fill(None), vec![], None),
            &build_tile_descriptors(&[]),
        );
        let doc = RbfDoc {
            top: Some(1),
            children: vec![row],
        };
        let bytes = doc.serialize().unwrap();
        assert_eq!(RbfDoc::parse(&bytes).unwrap(), doc);
        let text = String::from_utf8_lossy(&bytes);
        assert!(text.contains("PAN_iFruitLogo"));
        assert!(text.contains("IFRUIT_CAP_3"));
        assert!(!text.contains("PAN_HomeAssistant"));
        assert!(!text.contains("RESTORE_FOCUS"));
    }

    #[test]
    fn companion_layer_is_available_in_every_app_slot() {
        for slot in 1..=3 {
            let mut apps = vec![("other".into(), "Example".into(), "1".into(), true); slot - 1];
            apps.push(("ha_companion".into(), "Home Assistant".into(), "1".into(), true));
            let row = build_custom_tiles_row(
                ui_panel("Template", vec![], lp_fill(None), vec![], None),
                &build_tile_descriptors(&apps),
            );
            let doc = RbfDoc { top: Some(1), children: vec![row] };
            let bytes = doc.serialize().unwrap();
            assert_eq!(RbfDoc::parse(&bytes).unwrap(), doc);
            let text = String::from_utf8_lossy(&bytes);
            assert_eq!(text.matches("PAN_HomeAssistant").count(), 3);
            assert!(!text.contains("IFRUIT_HOUSE_0"));
            for idx in 1..=3 {
                assert_eq!(text.matches(&format!("IFRUIT_HOUSE_{idx}")).count(), 1);
            }
        }
    }

    #[test]
    fn vice_art_is_bounded_and_cannot_take_phone_focus() {
        let doc = RbfDoc { top: Some(1), children: vec![vice_backdrop()] };
        let bytes = doc.serialize().unwrap();
        assert_eq!(doc, RbfDoc::parse(&bytes).unwrap());
        assert!(bytes.len() < 48 * 1024);
        let data = String::from_utf8_lossy(&bytes);
        assert_eq!(data.matches("PAN_ViceBay").count(), 1);
        // Frontier paints status content first. A full bleed fill hides it.
        let RbfNode::Element { children, .. } =
            doc.find_item_by_text("Name", "RECT_Night").unwrap() else { panic!() };
        assert!(children.contains(&lp_fill(Some((0., 108., 0., 0.)))));
        for forbidden in ["TiledTextureId", "BehaviorSet", "BindingSet", "UIText"] {
            assert!(!data.contains(forbidden));
        }
    }

    #[test]
    fn sunset_is_native_art_without_focus_or_texture_bindings() {
        let doc = RbfDoc { top: Some(1), children: vec![sunset_art()] };
        let bytes = doc.serialize().unwrap();
        assert_eq!(doc, RbfDoc::parse(&bytes).unwrap());
        let data = String::from_utf8_lossy(&bytes);
        assert_eq!(data.matches("RECT_Sunset").count(), 18);
        for forbidden in ["TiledTextureId", "BehaviorSet", "BindingSet", "UILabel"] {
            assert!(!data.contains(forbidden));
        }
    }

    #[test]
    fn media_controls_have_only_three_buttons_with_media_focus() {
        let doc = RbfDoc {
            top: Some(1),
            children: vec![build_card_controls(">")],
        };
        let bytes = doc.serialize().unwrap();
        assert_eq!(doc, RbfDoc::parse(&bytes).unwrap());
        let data = String::from_utf8_lossy(&bytes);
        assert_eq!(data.matches("BTN_CCtl").count(), 3);
        assert!(!data.contains("TXT_CVol"));
        assert_eq!(data.matches(EV_NAME_CARD_FOCUS).count(), 3);
        for event in [
            EV_NAME_CARD_PREV,
            EV_NAME_CARD_PLAYPAUSE,
            EV_NAME_CARD_NEXT,
            EV_NAME_CARD_FOCUS,
        ] {
            assert!(data.contains(event));
        }
    }

    #[test]
    fn flow_link_uses_rbf0_key_attr_and_nattr_header() {
        let link = flow_link("to_app_custom", &["app_custom"]);
        let RbfNode::Element { hdr, .. } = &link else {
            panic!("expected element");
        };
        assert_eq!(*hdr, [0, 0, 0, 0, 1, 0]);
        assert_eq!(node_attr_str(&link, "key"), Some("to_app_custom"));
    }

    #[test]
    fn patches_phone_launcher_with_resource_loader_and_scene_host() {
        let mut doc = RbfDoc {
            top: Some(1),
            children: vec![el(
                "Item",
                vec![
                    val("ID", "app_homescreen_view"),
                    el("LinkMap", vec![]),
                    el("Children", vec![]),
                ],
            )],
        };

        assert!(patch_phone_launcher(&mut doc));
        assert!(!patch_phone_launcher(&mut doc));
        assert!(has_custom_launcher_state(&doc));
    }

    #[test]
    fn native_theme_preserves_independent_button_styles() {
        let example = include_str!("../../docs/DEVKIT.md")
            .split("~~~json")
            .nth(1)
            .unwrap()
            .split("~~~")
            .next()
            .unwrap();
        let layout = crate::layout::Layout::parse(example.as_bytes()).unwrap();
        let mut doc = build_layout_screen(1, "Test", &layout);
        let bg = find_doc_item_mut(&mut doc, "Name", "RECT_Background").unwrap();
        assert!(has_child_text(bg, "Color", "COLOR_BACKGROUND_LIGHT"));
        for (id, fill, radius) in [(3, "COLOR_PURPLE", 48.), (4, "COLOR_PHONE_OS_BLUE", 10.)] {
            let button =
                find_doc_item_mut(&mut doc, "Name", &format!("BTN_{}", CLIENT_ACTIONS[id]))
                    .unwrap();
            let surface = find_item_mut(button, "Name", "RECT_Bg").unwrap();
            assert!(has_child_text(surface, "Color", fill));
            assert_eq!(layout.theme.buttons[id].radius, radius);
        }
        let mut raw: serde_json::Value = serde_json::from_str(example).unwrap();
        for theme in [
            r#"null"#,
            r#"{"gap":33}"#,
            r#"{"radius":-1}"#,
            r#"{"text":"invalid"}"#,
            r#"{"buttons":{"5":{}}}"#,
            r#"{"buttons":{"1":{"unknown":"red"}}}"#,
        ] {
            raw["theme"] = serde_json::from_str(theme).unwrap();
            assert!(crate::layout::Layout::parse(raw.to_string().as_bytes()).is_err());
        }
    }

    #[test]
    fn home_panel_groups_all_actions_in_reading_order() {
        let layout = crate::layout::Layout::parse(include_bytes!(
            "../../sdk/templates/home_panel/layout.json"
        ))
        .unwrap();
        let mut doc = build_layout_screen(1, "Home Panel", &layout);
        let column = find_doc_item_mut(&mut doc, "Name", "SP_Options").unwrap();
        let nav = find_behavior_mut(column, "navigable").unwrap();
        assert!(find_child_mut(nav, "NavData").is_none());
        let Some(RbfNode::Element { children: rows, .. }) = find_child_mut(column, "Children")
        else {
            panic!()
        };
        let mut action = 0;
        let mut counts = vec![];
        for row in rows {
            assert!(find_behavior_mut(row, "focusable").is_none());
            if find_behavior_mut(row, "navigable").is_none() {
                continue;
            }
            let Some(RbfNode::Element {
                children: controls, ..
            }) = find_child_mut(row, "Children")
            else {
                panic!()
            };
            let start = action;
            for control in controls {
                if find_behavior_mut(control, "focusable").is_none() {
                    continue;
                }
                let select = find_behavior_mut(control, "selectable").unwrap();
                let op = find_child_mut(select, "ScriptEventOp").unwrap();
                assert!(has_child_text(op, "HashParameter", CLIENT_ACTIONS[action]));
                action += 1;
            }
            counts.push(action - start);
        }
        assert_eq!(counts, [1, 1, 2, 1, 1]);
        let mut fields = layout.pages[0].clone();
        for level in ["0", "40", "100"] {
            fields[7] = level.into();
            assert_eq!(layout.display(&fields)[7], format!("{level}%"));
        }
    }

    #[test]
    fn extended_controls_bind_fields_and_all_twelve_actions() {
        let raw = r#"{"version":2,"rows":["switch","range","quad","trio","pair"],"pages":[["Lamp","Unknown","Level","50","a","b","c","d","e","f","g","h","i"]]}"#;
        let layout = crate::layout::Layout::parse(raw.as_bytes()).unwrap();
        let doc = build_layout_screen(1, "Panel", &layout);
        let bytes = doc.serialize().unwrap();
        assert_eq!(doc, RbfDoc::parse(&bytes).unwrap());
        let data = String::from_utf8_lossy(&bytes);
        for (i, key) in CLIENT_ACTIONS.iter().enumerate() {
            assert!(data.contains(key));
            assert_eq!(
                crate::ev_hook::classify_event(
                    crate::ev_hook::EV_ACTION,
                    crate::ev_hook::joaat_ci(key.as_bytes())
                ),
                format!("client_act_{i}")
            );
        }
        let indicators = layout.indicators();
        assert_eq!(indicators.len(), 12);
        for (field, kind) in &indicators {
            assert!(data.contains(&kind.marker(*field)));
        }
        for (power, level, count) in [
            ("Unknown", "0", 0),
            ("On", "1", 2),
            ("Off", "50", 6),
            ("On", "100", 11),
        ] {
            let mut page = layout.pages[0].clone();
            page[1] = power.into();
            page[3] = level.into();
            let shown = layout.display(&page);
            assert_eq!(
                indicators
                    .iter()
                    .filter(|(field, kind)| kind.visible(&shown[*field]))
                    .count(),
                count
            );
        }
    }

    #[test]
    fn layout_roundtrips_with_six_distinct_actions() {
        for raw in [
            include_str!("../../sdk/templates/home_panel/layout.json"),
            r#"{"version":1,"rows":["meter","stepper","pair","action","primary"],"pages":[["Volume","75","Room","a","b","c","d","e"]]}"#,
            r#"{"version":1,"rows":["text","pair","trio","action"],"pages":[["test","a","b","c","d","e","f","g"]]}"#,
        ] {
            let layout = crate::layout::Layout::parse(raw.as_bytes()).unwrap();
            let doc = build_layout_screen(1, "Panel", &layout);
            let bytes = doc.serialize().unwrap();
            assert_eq!(doc, RbfDoc::parse(&bytes).unwrap());
            let data = String::from_utf8_lossy(&bytes);
            for (i, key) in CLIENT_ACTIONS.iter().take(6).enumerate() {
                assert!(data.contains(key));
                assert_eq!(
                    crate::ev_hook::classify_event(0, crate::ev_hook::joaat_ci(key.as_bytes())),
                    format!("client_act_{i}")
                );
            }
            for i in 0..layout.pages[0].len() {
                assert!(data.contains(&format!("IFRUIT_ROW_{i}")))
            }
        }
    }

    #[test]
    fn builds_clean_store_screen_without_now_playing_clutter() {
        let apps = vec![["Hello World".into(), "Version 1".into(), "Install".into()]];
        let doc = build_store_screen(1, "My phone", "Select an app", &apps, false);
        let bytes = doc.serialize().unwrap();
        let parsed = RbfDoc::parse(&bytes).unwrap();
        assert_eq!(doc, parsed);
        assert!(bytes
            .windows(b"SCRN_App_IfruitStore_1".len())
            .any(|w| w == b"SCRN_App_IfruitStore_1"));
        assert!(!bytes
            .windows(b"NOW PLAYING".len())
            .any(|w| w == b"NOW PLAYING"));
    }
}

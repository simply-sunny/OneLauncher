//! Style and theme (System / Dark / Light) pickers, shared by the
//! onboarding Appearance step and Settings > Appearance so the two stay identical

use std::{cell::RefCell, rc::Rc};

use accesskit::Toggled;
use freya::prelude::*;

use super::appearance::{ThemeFileMenu, create_theme};
use crate::AppAssets;
use crate::components::{Icon, IconType, open_menu_at};
use crate::hooks::{Actions, use_dispatch};
use crate::i18n::t;
use crate::theme::{
    Style, Theme, colors, counterpart, family_name, light_variant, resolve_theme, rounded,
    rounded_px, system_pair, system_theme_id, text_size, themes,
};
use crate::ui::border_all_color;

#[derive(Clone, Copy, PartialEq, Eq)]
pub(crate) enum Mode {
    System,
    Dark,
    Light,
}

#[derive(Clone, PartialEq)]
pub(super) struct RadioGroup {
    options: Rc<[(AccessibilityId, bool)]>,
}

impl RadioGroup {
    pub(super) fn use_options(available: impl IntoIterator<Item = bool>) -> Self {
        let ids = use_hook(|| Rc::new(RefCell::new(Vec::new())));
        let mut ids = ids.borrow_mut();
        let options = available
            .into_iter()
            .enumerate()
            .map(|(index, available)| {
                if index == ids.len() {
                    ids.push(AccessibilityId::new_unique());
                }
                (ids[index], available)
            })
            .collect();
        Self { options }
    }

    pub(super) fn id(&self, index: usize) -> AccessibilityId {
        self.options[index].0
    }

    pub(super) fn accessibility(
        &self,
        element: Rect,
        index: usize,
        selected: Option<usize>,
    ) -> Rect {
        let available = self.options[index].1;
        let tab_stop = selected
            .filter(|&i| self.options[i].1)
            .or_else(|| self.options.iter().position(|&(_, available)| available));
        element
            .a11y_id(self.id(index))
            .a11y_role(AccessibilityRole::RadioButton)
            .a11y_focusable(available)
            .a11y_builder(|node| {
                node.set_toggled(Toggled::from(selected == Some(index)));
                if !available {
                    node.set_disabled();
                }
            })
            // Freya includes only the member whose ID matches the group in Tab
            // traversal, but assistive technology can still focus any enabled radio.
            .map(tab_stop, |element, stop| {
                element.a11y_member_of(self.id(stop))
            })
    }

    pub(super) fn activate(&self, index: usize, select: impl FnOnce(usize)) {
        if self.options[index].1 {
            self.id(index).request_focus();
            select(index);
        }
    }

    /// Apply after `on_press` because Freya stores one handler per event.
    pub(super) fn keyboard(
        self,
        element: Rect,
        index: usize,
        select: impl Fn(usize) + 'static,
    ) -> Rect {
        element.on_key_down(move |event: Event<KeyboardEventData>| {
            if event.is_press_event() {
                self.activate(index, &select);
                return;
            }
            if !event.modifiers.is_empty() {
                return;
            }
            let forward = match event.key {
                Key::Named(NamedKey::ArrowRight | NamedKey::ArrowDown) => true,
                Key::Named(NamedKey::ArrowLeft | NamedKey::ArrowUp) => false,
                _ => return,
            };
            event.prevent_default();
            event.stop_propagation();
            if let Some(next) =
                next_radio(index, self.options.len(), forward, |i| self.options[i].1)
            {
                self.activate(next, &select);
            }
        })
    }
}

fn next_radio(
    index: usize,
    count: usize,
    forward: bool,
    available: impl Fn(usize) -> bool,
) -> Option<usize> {
    (1..count)
        .map(|step| {
            if forward {
                (index + step) % count
            } else {
                (index + count - step) % count
            }
        })
        .find(|&next| available(next))
}

pub(super) fn radio_focus_visible(focus: Focus, selected: bool) -> bool {
    focus == Focus::Keyboard || (focus.is_focused() && !selected)
}

/// Splits a theme id into the family (named by its dark variant) and the light/dark/system mode
pub(crate) fn split_theme(id: &str) -> (String, Mode) {
    if let Some((dark, _)) = system_pair(id) {
        return (dark, Mode::System);
    }
    let theme = resolve_theme(id);
    if theme.colors.light {
        let dark = counterpart(&theme.id).unwrap_or_else(|| theme.id.clone());
        (dark, Mode::Light)
    } else {
        (theme.id.clone(), Mode::Dark)
    }
}

pub(crate) fn compose_theme(family: &str, mode: Mode) -> Option<String> {
    id_for_mode(
        family,
        resolve_theme(family).colors.light,
        light_variant(family),
        mode,
    )
}

fn id_for_mode(
    family: &str,
    light_only: bool,
    light_variant: Option<String>,
    mode: Mode,
) -> Option<String> {
    match mode {
        Mode::System => light_variant.map(|_| system_theme_id(family)),
        Mode::Dark => (!light_only).then(|| family.to_string()),
        Mode::Light if light_only => Some(family.to_string()),
        Mode::Light => light_variant,
    }
}

/// Families with both a dark and a light variant, built-ins first, named by their dark id
fn palette_families() -> Vec<Rc<Theme>> {
    themes()
        .into_iter()
        .filter(|theme| !theme.colors.light)
        .filter(|theme| light_variant(&theme.id).is_some())
        .collect()
}

pub(crate) fn section(title: &str, body: impl IntoElement) -> impl IntoElement {
    section_with_action(title, None, body)
}

/// A section whose header row ends with `action`
pub(crate) fn section_with_action(
    title: &str,
    action: Option<Element>,
    body: impl IntoElement,
) -> impl IntoElement {
    rect()
        .vertical()
        .width(Size::fill())
        .spacing(8.)
        .child(
            rect()
                .horizontal()
                .width(Size::fill())
                .content(Content::Flex)
                .cross_align(Alignment::Center)
                .child(
                    label()
                        .text(title.to_string())
                        .width(Size::flex(1.))
                        .font_size(text_size(14.))
                        .font_weight(FontWeight::MEDIUM)
                        .color(colors::fg_primary()),
                )
                .maybe_child(action),
        )
        .child(body)
}

/// Unselected outlines and marks need more presence than the stock component border, which
/// all but disappears on the light themes
fn quiet_outline() -> Color {
    colors::fg_secondary().with_a(120)
}

const PALETTE_CARD_MIN_W: f32 = 150.;
const GRID_GAP: f32 = 10.;
const ONBOARDING_PALETTES: usize = 4;

fn grid_columns(width: f32) -> usize {
    if width <= 0. {
        return ONBOARDING_PALETTES;
    }
    (((width + GRID_GAP) / (PALETTE_CARD_MIN_W + GRID_GAP)).floor() as usize).max(1)
}

fn grid(tiles: Vec<Element>, columns: usize) -> impl Iterator<Item = Element> {
    let mut tiles = tiles.into_iter();
    std::iter::from_fn(move || {
        let row: Vec<Element> = tiles.by_ref().take(columns).collect();
        if row.is_empty() {
            return None;
        }
        let filler = columns - row.len();
        Some(
            rect()
                .horizontal()
                .width(Size::fill())
                .content(Content::Flex)
                .spacing(GRID_GAP)
                .children(row)
                .children((0..filler).map(|_| rect().width(Size::flex(1.)).into_element()))
                .into_element(),
        )
    })
}

pub(crate) fn style_picker(style: Style) -> impl IntoElement {
    let selected = Style::ALL.iter().position(|&option| option == style);
    let radio = RadioGroup::use_options(Style::ALL.map(|_| true));
    rect()
        .horizontal()
        .width(Size::fill())
        .content(Content::Flex)
        .spacing(GRID_GAP)
        .a11y_role(AccessibilityRole::RadioGroup)
        .a11y_alt(t("oneclient.settings.appearance.style"))
        .children(Style::ALL.iter().enumerate().map(|(index, &style)| {
            StyleCard {
                style,
                index,
                selected,
                radio: radio.clone(),
            }
            .into_element()
        }))
}

pub(crate) fn palette_picker(theme_id: &str, style: Style, manage: bool) -> impl IntoElement {
    let (family, mode) = split_theme(theme_id);
    let show_light = match mode {
        Mode::Light => true,
        Mode::Dark => false,
        Mode::System => colors::is_light(),
    };

    let mut palettes = palette_families();
    if !manage {
        palettes.truncate(ONBOARDING_PALETTES);
    }
    let selected_index = palettes.iter().position(|theme| theme.id == family);
    let families: Rc<[String]> = palettes.iter().map(|theme| theme.id.clone()).collect();
    let radio = RadioGroup::use_options(palettes.iter().map(|_| true));
    let tiles = palettes
        .into_iter()
        .enumerate()
        .map(|(index, dark)| {
            let preview = show_light
                .then(|| light_variant(&dark.id))
                .flatten()
                .unwrap_or_else(|| dark.id.clone());
            PaletteCard {
                selected_index,
                index,
                families: families.clone(),
                radio: radio.clone(),
                preview,
                style,
                manage,
            }
            .into_element()
        })
        .chain(manage.then(|| NewPaletteTile.into_element()))
        .collect();

    let mut width = use_state(|| 0f32);
    let columns = if manage {
        grid_columns(*width.read())
    } else {
        ONBOARDING_PALETTES
    };

    rect()
        .vertical()
        .width(Size::fill())
        .on_sized(move |event: Event<SizedEventData>| {
            width.set_if_modified(event.data().area.width());
        })
        .a11y_role(AccessibilityRole::RadioGroup)
        .a11y_alt(t("oneclient.settings.appearance.colors"))
        .spacing(GRID_GAP)
        .children(grid(tiles, columns))
}

/// Card-sized ghost button that creates a custom theme and opens it in the editor
/// Handlers read the live setting at press time instead of capturing this render's picks: a
/// press can reach a closure from an earlier render, which would apply a stale combination
pub(crate) fn theme_mode_picker(theme_id: &str, dispatch: &Actions) -> impl IntoElement {
    const MODES: [Mode; 3] = [Mode::Light, Mode::Dark, Mode::System];
    const HEIGHT: f32 = 34.;
    let (family, mode) = split_theme(theme_id);
    let choices = MODES.map(|option| compose_theme(&family, option).is_some());
    let radio = RadioGroup::use_options(choices);
    let selected = MODES.iter().position(|&option| option == mode);
    let select = {
        let dispatch = dispatch.clone();
        move |index: usize| {
            dispatch.edit_settings(|settings| {
                let (family, _) = split_theme(&settings.theme);
                if let Some(id) = compose_theme(&family, MODES[index]) {
                    settings.theme = id;
                }
            });
        }
    };

    let segments = [
        t("oneclient.settings.appearance.theme.light"),
        t("oneclient.settings.appearance.theme.dark"),
        t("oneclient.settings.appearance.theme.system"),
    ]
    .into_iter()
    .enumerate()
    .map(|(index, text)| {
        let select = select.clone();
        let key_select = select.clone();
        let radio = radio.clone();
        let pointer_radio = radio.clone();
        let available = choices[index];
        let active = selected == Some(index);
        let a11y_id = radio.id(index);
        let focus = use_focus(a11y_id);
        let segment = rect()
            .width(Size::flex(1.))
            .height(Size::px(HEIGHT))
            .center()
            .corner_radius(rounded(7.));
        radio
            .accessibility(segment, index, selected)
            .maybe(active, |el| el.background(colors::brand()))
            .a11y_alt(text)
            .maybe(radio_focus_visible(focus(), active), |el| {
                let stroke = if active {
                    colors::on_brand()
                } else {
                    colors::fg_primary()
                };
                el.border(border_all_color(2., stroke).alignment(BorderAlignment::Inner))
            })
            .maybe(available, |el| {
                radio.keyboard(
                    el.cursor(CursorIcon::Pointer)
                        .on_press(move |_| pointer_radio.activate(index, &select)),
                    index,
                    key_select,
                )
            })
            .child(
                label()
                    .text(text.to_string())
                    .font_size(text_size(13.))
                    .font_weight(FontWeight::MEDIUM)
                    .color(if !available {
                        colors::fg_secondary().with_a(138)
                    } else if active {
                        colors::on_brand()
                    } else {
                        colors::fg_primary().with_a(190)
                    }),
            )
            .into_element()
    });

    rect()
        .background(colors::component_bg())
        .horizontal()
        .width(Size::fill())
        .content(Content::Flex)
        .a11y_role(AccessibilityRole::RadioGroup)
        .a11y_alt(t("oneclient.settings.appearance.mode"))
        .spacing(4.)
        .padding(4.)
        .corner_radius(rounded(10.))
        .border(border_all_color(1., quiet_outline()))
        .children(segments)
}

const CARD_RING: f32 = 2.;
const MINIATURE_HEIGHT: f32 = 64.;
const FOOTER_HEIGHT: f32 = 34.;
const AA_SIZE: f32 = 54.;

fn card_frame(selected: bool, show_focus: bool, body: Rect) -> Rect {
    let rim = if selected || show_focus {
        CARD_RING
    } else {
        1.
    };
    let outer_radius = rounded_px(12.);
    rect()
        .width(Size::fill())
        .margin(Gaps::new_all(CARD_RING - rim))
        .padding(rim)
        .corner_radius(CornerRadius::new_all(outer_radius - (CARD_RING - rim)))
        .border(
            border_all_color(
                rim,
                if show_focus {
                    colors::fg_primary()
                } else if selected {
                    colors::brand()
                } else {
                    quiet_outline()
                },
            )
            .alignment(BorderAlignment::Inner),
        )
        .cursor(CursorIcon::Pointer)
        .child(
            body.width(Size::fill())
                .corner_radius(CornerRadius::new_all((outer_radius - CARD_RING).max(0.)))
                .overflow(Overflow::Clip)
                .background(colors::card()),
        )
}

#[derive(PartialEq)]
struct StyleCard {
    style: Style,
    index: usize,
    selected: Option<usize>,
    radio: RadioGroup,
}

impl Component for StyleCard {
    fn render(&self) -> impl IntoElement {
        let (style, index) = (self.style, self.index);
        let selected = self.selected == Some(index);
        let dispatch = use_dispatch();
        let radio = self.radio.clone();
        let pointer_radio = radio.clone();
        let focus = use_focus(radio.id(index));
        let show_focus = radio_focus_visible(focus(), selected);
        let blurb = match style {
            Style::PolyGlass => t("oneclient.onboarding.preferences.style.polyglass"),
            Style::Minecraft => t("oneclient.onboarding.preferences.style.minecraft"),
        };
        let weight = if style.pixel() {
            FontWeight::NORMAL
        } else {
            FontWeight::SEMI_BOLD
        };
        let sample = rect()
            .width(Size::px(AA_SIZE))
            .height(Size::px(AA_SIZE))
            .center()
            .corner_radius(CornerRadius::new_all(10. * style.radius_scale()))
            .background(colors::page())
            .border(border_all_color(1., colors::component_border()))
            .child(
                rect()
                    .offset_x(if style.pixel() { 1. } else { 0.5 })
                    .offset_y(if style.pixel() { -0.5 } else { 0. })
                    .child(
                        label()
                            .text("Aa")
                            .font_family(style.font())
                            .font_size(26.)
                            .font_weight(weight)
                            .color(colors::fg_primary()),
                    ),
            );
        let text = rect()
            .vertical()
            .width(Size::flex(1.))
            .spacing(2.)
            .child(
                label()
                    .text(style.name())
                    .font_family(style.font())
                    .font_size(style.text_size(14.))
                    .font_weight(weight)
                    .color(colors::fg_primary()),
            )
            .child(
                label()
                    .text(blurb.to_string())
                    .width(Size::fill())
                    .max_lines(2)
                    .text_overflow(TextOverflow::Ellipsis)
                    .font_family(style.font())
                    .font_size(style.text_size(11.5))
                    .color(colors::fg_secondary()),
            );
        let body = rect()
            .horizontal()
            .content(Content::Flex)
            .cross_align(Alignment::Center)
            .spacing(14.)
            .padding(12.)
            .maybe(selected, |el| el.background(colors::brand().with_a(40)))
            .child(sample)
            .child(text)
            .child(selection_mark(selected));
        let select = move |picked: usize| {
            dispatch.edit_settings(|settings| settings.style = Style::ALL[picked].id().into());
        };
        let key_select = select.clone();
        let card = card_frame(selected, show_focus, body)
            .a11y_alt(style.name())
            .on_press(move |_| pointer_radio.activate(index, &select));
        let card = radio.accessibility(card, index, self.selected);
        rect()
            .width(Size::flex(1.))
            .child(radio.keyboard(card, index, key_select))
    }
}

#[derive(PartialEq)]
struct PaletteCard {
    index: usize,
    families: Rc<[String]>,
    radio: RadioGroup,
    /// Variant the miniature is drawn with
    preview: String,
    selected_index: Option<usize>,
    style: Style,
    manage: bool,
}

impl Component for PaletteCard {
    fn render(&self) -> impl IntoElement {
        let theme = resolve_theme(&self.preview);
        let theme: &Theme = &theme;
        let selected = self.selected_index == Some(self.index);
        let dispatch = use_dispatch();
        let index = self.index;
        let radio = self.radio.clone();
        let pointer_radio = radio.clone();
        let focus = use_focus(radio.id(index));
        let show_focus = radio_focus_visible(focus(), selected);
        // Shared by the kebab button and a right-click anywhere on the card
        let menu_at = use_state(|| None::<(f32, f32)>);
        let name = family_name(&theme.name);
        let palette = theme.colors;

        let dot = |fill: Color| {
            rect()
                .width(Size::px(9.))
                .height(Size::px(9.))
                .corner_radius(rounded(5.))
                .background(fill)
                .border(border_all_color(1., quiet_outline()))
                .into_element()
        };
        let footer = rect()
            .horizontal()
            .width(Size::fill())
            .height(Size::px(FOOTER_HEIGHT))
            .content(Content::Flex)
            .cross_align(Alignment::Center)
            .spacing(8.)
            .padding(Gaps::new(0., if self.manage { 34. } else { 10. }, 0., 10.))
            .maybe(selected, |el| el.background(colors::brand().with_a(40)))
            .maybe(self.style.pixel(), |el| block_edges(el, true))
            .child(
                label()
                    .text(name.clone())
                    .width(Size::flex(1.))
                    .max_lines(1)
                    .text_overflow(TextOverflow::Ellipsis)
                    .font_size(text_size(12.))
                    .font_weight(FontWeight::MEDIUM)
                    .color(colors::fg_primary()),
            )
            .child(
                rect()
                    .horizontal()
                    .spacing(3.)
                    .children([palette.page.0, palette.card.0, palette.accent.0].map(dot)),
            );

        let families = self.families.clone();
        let select = move |picked: usize| {
            dispatch.edit_settings(|settings| {
                let (_, mode) = split_theme(&settings.theme);
                if let Some(id) = compose_theme(&families[picked], mode) {
                    settings.theme = id;
                }
            });
        };
        let key_select = select.clone();

        let body = rect()
            .vertical()
            .child(miniature(theme, self.style))
            .child(
                rect()
                    .width(Size::fill())
                    .height(Size::px(1.))
                    .background(colors::component_border()),
            )
            .child(footer);
        let card = card_frame(selected, show_focus, body)
            .a11y_alt(name)
            .on_press(move |_| pointer_radio.activate(index, &select));

        let card = radio.accessibility(card, index, self.selected_index);
        rect()
            .width(Size::flex(1.))
            .maybe(self.manage, |el| {
                el.on_secondary_down(open_menu_at(menu_at))
            })
            .child(radio.keyboard(card, index, key_select))
            .maybe_child(self.manage.then(|| ThemeFileMenu {
                id: theme.id.clone(),
                name: family_name(&theme.name),
                custom: !theme.is_builtin(),
                menu_at,
                top: CARD_RING + MINIATURE_HEIGHT + 1. + (FOOTER_HEIGHT - 24.) / 2.,
            }))
    }
}

#[derive(PartialEq)]
struct NewPaletteTile;

impl Component for NewPaletteTile {
    fn render(&self) -> impl IntoElement {
        let dispatch = use_dispatch();
        let key_dispatch = dispatch.clone();
        let a11y_id = use_a11y();
        let focus = use_focus(a11y_id);
        let text = t("oneclient.settings.appearance.theme.new");
        let body = rect()
            .height(Size::px(MINIATURE_HEIGHT + 1. + FOOTER_HEIGHT))
            .center()
            .horizontal()
            .spacing(6.)
            .background(colors::page_elevated())
            .maybe(colors::active_style().pixel(), |el| block_edges(el, true))
            .child(
                Icon::new(IconType::Plus)
                    .size(14.)
                    .color(colors::fg_secondary()),
            )
            .child(
                label()
                    .text(text)
                    .font_size(text_size(12.))
                    .font_weight(FontWeight::MEDIUM)
                    .color(colors::fg_secondary()),
            );
        rect().width(Size::flex(1.)).child(
            card_frame(false, focus() == Focus::Keyboard, body)
                .a11y_id(a11y_id)
                .a11y_role(AccessibilityRole::Button)
                .a11y_focusable(true)
                .a11y_alt(text)
                .on_press(move |_| create_theme(&dispatch))
                .on_key_down(move |event: Event<KeyboardEventData>| {
                    if event.is_press_event() {
                        create_theme(&key_dispatch);
                    }
                }),
        )
    }
}

fn selection_mark(selected: bool) -> Element {
    let mark = rect()
        .width(Size::px(20.))
        .height(Size::px(20.))
        .center()
        .corner_radius(rounded(10.));
    if selected {
        mark.background(colors::brand())
            .child(
                Icon::new(IconType::Check)
                    .size(14.)
                    .color(colors::on_brand()),
            )
            .into_element()
    } else {
        mark.border(border_all_color(1.5, quiet_outline()))
            .into_element()
    }
}

fn style_icon(style: Style, name: &str, size: f32, color: Color) -> Element {
    let pixel_path = format!("icons/pixel/{name}.svg");
    let path = if style.pixel() && AppAssets::get(&pixel_path).is_some() {
        pixel_path
    } else {
        format!("icons/{name}.svg")
    };
    let bytes = AppAssets::get_bytes(&path).unwrap_or_default();
    SvgViewer::new((path, bytes))
        .show_loader(false)
        .width(Size::px(size))
        .height(Size::px(size))
        .color(color)
        .into_element()
}

fn miniature(theme: &Theme, style: Style) -> Element {
    let palette = theme.colors;
    let pixel = style.pixel();
    let radius = |r: f32| CornerRadius::new_all(r * style.radius_scale());
    let text = move |value: &str, size: f32, color: Color| {
        label()
            .text(value.to_string())
            .font_family(style.font())
            .font_size(size)
            .max_lines(1)
            .text_overflow(TextOverflow::Ellipsis)
            .color(color)
    };
    // The pixel font draws visibly smaller at the same size, so it runs a step larger to
    // read the same as PolyGlass
    let (title_size, body_size) = if pixel { (13., 12.) } else { (12., 11.) };

    let top_bar = rect()
        .horizontal()
        .width(Size::fill())
        .cross_align(Alignment::Center)
        .spacing(6.)
        .child(style_icon(style, "icon-logo", 12., palette.text.0))
        .child(
            text("OneClient", title_size, palette.text.0).font_weight(if pixel {
                FontWeight::NORMAL
            } else {
                FontWeight::BOLD
            }),
        );

    let instance = rect()
        .horizontal()
        .width(Size::fill())
        .height(Size::flex(1.))
        .content(Content::Flex)
        .cross_align(Alignment::Center)
        .spacing(6.)
        .padding(Gaps::new(3., 3., 3., 6.))
        .corner_radius(radius(6.))
        .background(palette.card.0)
        .border(border_all_color(1., palette.border.0))
        .maybe(pixel, |el| block_edges(el, false))
        .child(
            rect()
                .width(Size::px(12.))
                .height(Size::px(12.))
                .corner_radius(radius(3.))
                .background(palette.accent.0.with_a(90)),
        )
        .child(text("Survival", body_size, palette.text.0).width(Size::flex(1.)))
        .child(play_button(theme, style));

    rect()
        .vertical()
        .width(Size::fill())
        .height(Size::px(MINIATURE_HEIGHT))
        .content(Content::Flex)
        .padding(9.)
        .spacing(6.)
        .background(palette.page.0)
        .maybe(pixel, |el| block_edges(el, true))
        .child(top_bar)
        .child(instance)
        .into_element()
}

fn block_edges(el: Rect, raised: bool) -> Rect {
    let (light, dark) = (Color::WHITE.with_a(70), Color::BLACK.with_a(110));
    let (top_left, bottom_right) = if raised { (light, dark) } else { (dark, light) };
    let edge = |top: f32, right: f32, bottom: f32, left: f32, color: Color| {
        Border::new()
            .fill(color)
            .width(BorderWidth {
                top,
                right,
                bottom,
                left,
            })
            .alignment(BorderAlignment::Inner)
    };
    el.border(edge(2., 0., 0., 2., top_left))
        .border(edge(0., 2., 2., 0., bottom_right))
}

fn play_button(theme: &Theme, style: Style) -> Element {
    let pixel = style.pixel();
    let accent = theme.colors.accent.0;
    rect()
        .width(Size::px(42.))
        .height(Size::px(18.))
        .center()
        .corner_radius(CornerRadius::new_all(5. * style.radius_scale()))
        .background(accent)
        .maybe(pixel, |el| block_edges(el, true))
        .child(
            label()
                .text("Play")
                .font_family(style.font())
                .font_size(if pixel { 11. } else { 10. })
                .font_weight(if pixel {
                    FontWeight::NORMAL
                } else {
                    FontWeight::SEMI_BOLD
                })
                .color(colors::on_color(accent)),
        )
        .into_element()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn unpaired_themes_only_offer_their_installed_mode() {
        for (light_only, own_mode) in [(false, Mode::Dark), (true, Mode::Light)] {
            for mode in [Mode::Dark, Mode::Light, Mode::System] {
                assert_eq!(
                    id_for_mode("custom", light_only, None, mode),
                    (mode == own_mode).then(|| "custom".to_string()),
                );
            }
        }
    }

    #[test]
    fn paired_themes_offer_each_mode() {
        for (mode, id) in [
            (Mode::Dark, "custom-dark"),
            (Mode::Light, "custom-light"),
            (Mode::System, "system:custom-dark"),
        ] {
            assert_eq!(
                id_for_mode("custom-dark", false, Some("custom-light".into()), mode).as_deref(),
                Some(id),
            );
        }
    }

    #[test]
    fn arrows_wrap_and_skip_unavailable_radio_options() {
        let choices = [true, false, true, false];
        let available = |i: usize| choices[i];
        assert_eq!(next_radio(0, choices.len(), true, available), Some(2));
        assert_eq!(next_radio(0, choices.len(), false, available), Some(2));
        assert_eq!(next_radio(2, choices.len(), true, available), Some(0));
        assert_eq!(next_radio(2, choices.len(), false, available), Some(0));
        assert_eq!(next_radio(0, 3, true, |i| i == 0), None);
    }

    #[test]
    fn radio_keyboard_focus_roves_and_preserves_activation() {
        use std::time::Duration;

        use accesskit::{Action, ActionRequest, TreeId};
        use freya_testing::TestingRunner;

        type Fixture = (State<Option<usize>>, State<Vec<AccessibilityId>>);

        fn app() -> impl IntoElement {
            let (selected, ids) = use_consume::<Fixture>();
            let radio = RadioGroup::use_options([true, false, true]);
            let kebab = use_a11y();
            use_hook(|| {
                let mut ids = ids;
                ids.set((0..3).map(|i| radio.id(i)).chain([kebab]).collect());
            });
            let select = move |index| {
                let mut selected = selected;
                selected.set(Some(index));
            };
            let checked = selected();
            rect()
                .horizontal()
                .on_global_key_down(|event: Event<KeyboardEventData>| {
                    assert_ne!(event.key, Key::Named(NamedKey::ArrowDown));
                })
                .child(
                    rect()
                        .horizontal()
                        .a11y_role(AccessibilityRole::RadioGroup)
                        .children((0..3).map(|index| {
                            let radio_button = radio.accessibility(
                                rect().width(Size::px(32.)).height(Size::px(24.)),
                                index,
                                checked,
                            );
                            if index == 1 {
                                return radio_button;
                            }
                            let pointer_radio = radio.clone();
                            radio.clone().keyboard(
                                radio_button
                                    .on_press(move |_| pointer_radio.activate(index, select)),
                                index,
                                select,
                            )
                        })),
                )
                .child(
                    rect()
                        .width(Size::px(28.))
                        .height(Size::px(24.))
                        .a11y_id(kebab)
                        .a11y_role(AccessibilityRole::Button)
                        .a11y_alt("Theme options")
                        .a11y_focusable(true),
                )
        }

        let (mut runner, (selected, ids)) = TestingRunner::new(
            app,
            (240., 160.).into(),
            |runner| {
                runner.provide_root_context(|| -> Fixture {
                    (State::create(None), State::create(vec![]))
                })
            },
            1.,
        );
        runner.poll_n(Duration::ZERO, 3);
        let focus_next = |runner: &mut TestingRunner| {
            runner.run_in(|| {
                Platform::get()
                    .current_window()
                    .send(UserEvent::FocusAccessibilityNode(
                        AccessibilityFocusStrategy::Forward(
                            AccessibilityFocusMovement::OutsideGroup,
                        ),
                    ));
            });
            runner.sync_and_update();
        };
        let assert_focus = |runner: &TestingRunner, index: usize| {
            runner.run_in(|| assert!(ids.peek()[index].is_focused()));
        };
        let press = |runner: &mut TestingRunner, key| {
            runner.press_key(key);
            runner.poll_n(Duration::ZERO, 3);
        };
        let request_at = |runner: &mut TestingRunner, action, index: usize| {
            let target_node = runner.run_in(|| ids.peek()[index]);
            let accepted = runner.send_accessibility_action(ActionRequest {
                action,
                target_node,
                target_tree: TreeId::ROOT,
                data: None,
            });
            runner.poll_n(Duration::ZERO, 3);
            accepted
        };

        focus_next(&mut runner);
        assert_focus(&runner, 0);
        press(&mut runner, Key::Named(NamedKey::Enter));
        runner.run_in(|| assert_eq!(*selected.peek(), Some(0)));

        press(&mut runner, Key::Named(NamedKey::ArrowRight));
        assert_focus(&runner, 2);
        runner.run_in(|| assert_eq!(*selected.peek(), Some(2)));
        focus_next(&mut runner);
        assert_focus(&runner, 3);
        focus_next(&mut runner);
        assert_focus(&runner, 2);

        press(&mut runner, Key::Named(NamedKey::ArrowDown));
        assert_focus(&runner, 0);
        runner.run_in(|| assert_eq!(*selected.peek(), Some(0)));

        runner.click_cursor((80., 12.));
        runner.poll_n(Duration::ZERO, 3);
        assert_focus(&runner, 2);
        runner.run_in(|| assert_eq!(*selected.peek(), Some(2)));
        press(&mut runner, Key::Named(NamedKey::ArrowLeft));
        assert_focus(&runner, 0);
        runner.run_in(|| assert_eq!(*selected.peek(), Some(0)));

        assert!(!request_at(&mut runner, Action::Focus, 1));
        assert!(request_at(&mut runner, Action::Focus, 2));
        assert_focus(&runner, 2);
        runner.run_in(|| assert_eq!(*selected.peek(), Some(0)));
        press(&mut runner, Key::Character(" ".into()));
        runner.run_in(|| assert_eq!(*selected.peek(), Some(2)));
        assert!(request_at(&mut runner, Action::Click, 0));
        assert_focus(&runner, 0);
        runner.run_in(|| assert_eq!(*selected.peek(), Some(0)));
    }
}

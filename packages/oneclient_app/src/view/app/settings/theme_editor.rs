use std::time::Duration;

use freya::prelude::*;
use freya::router::RouterContext;

use super::{section_header, settings_page, settings_row};
use crate::components::{
    Button, ColorPicker, Dropdown, Icon, IconType, Segment, SegmentedControl, TextInput,
};
use crate::hooks::{use_debounced, use_dispatch};
use crate::i18n::t;
use crate::routes::Route;
use crate::theme::colors::{self, Hex, Palette};
use crate::theme::{Theme, family_name, family_taken, family_variants, save_theme, variant_name};
use crate::view::app::settings::appearance_picker::{compose_theme, split_theme};

const BORDER_OPACITIES: [u8; 7] = [5, 10, 15, 20, 30, 45, 60];
#[derive(PartialEq)]
pub struct SettingsThemeEditor {
    pub id: String,
}

impl Component for SettingsThemeEditor {
    fn render(&self) -> impl IntoElement {
        let dispatch = use_dispatch();
        let variants = use_hook(|| family_variants(&self.id));
        let dark = use_state(|| (*variants[0]).clone());
        let light = use_state(|| (*variants[variants.len() - 1]).clone());
        let ids = [dark.peek().id.clone(), light.peek().id.clone()];
        let editing_light = use_state(|| colors::active_theme().colors.light);
        let draft = if *editing_light.read() { light } else { dark };
        let name = use_state(|| family_name(&dark.peek().name));
        let mut more = use_state(|| false);

        // Dark and Light are added per variant, so they are dropped from the typed name
        let family = family_name(&name.read());
        let finish = |theme: &Theme| {
            let mut theme = theme.clone();
            theme.name = variant_name(&family, theme.colors.light);
            theme
        };
        let edited = finish(&draft.read());
        let both = [finish(&dark.read()), finish(&light.read())];
        let valid = !family.is_empty() && !family_taken(&family, &[&ids[0], &ids[1]]);

        let settled = use_debounced(edited.clone(), Duration::from_millis(120));
        use_side_effect_with_deps(&settled.read().clone(), |theme| {
            colors::preview(Some(theme.clone()));
        });
        use_drop(|| colors::preview(None));

        let mut saving = use_state(|| false);
        let save = {
            move |_| {
                let both = both.clone();
                let family = ids[0].clone();
                let dispatch = dispatch.clone();
                saving.set(true);
                spawn(async move {
                    let mut saved = Ok(String::new());
                    for theme in both {
                        saved = save_theme(theme).await;
                        if saved.is_err() {
                            break;
                        }
                    }
                    match saved {
                        Ok(_) => {
                            dispatch.edit_settings(|settings| {
                                let (_, mode) = split_theme(&settings.theme);
                                if let Some(id) = compose_theme(&family, mode) {
                                    settings.theme = id;
                                }
                            });
                            let _ = RouterContext::get().push(Route::SettingsAppearance {});
                        }
                        Err(err) => {
                            saving.set(false);
                            tracing::error!("Failed to save theme: {err:#}");
                            dispatch
                                .notify("Couldn't save the theme")
                                .body(format!("{err:#}"))
                                .error()
                                .toast_only()
                                .send();
                        }
                    }
                });
            }
        };

        settings_page()
            .child(settings_row(
                IconType::Pencil01,
                "Name",
                "Saved as a JSON file in the launcher's themes folder.",
                rect()
                    .width(Size::px(220.))
                    .child(TextInput::new(name).placeholder("My theme")),
            ))
            .child(settings_row(
                IconType::Moon01,
                t("oneclient.settings.theme_editor.variant.title"),
                t("oneclient.settings.theme_editor.variant.description"),
                SegmentedControl::new(editing_light)
                    .segment(
                        Segment::new(false).label(t("oneclient.settings.appearance.theme.dark")),
                    )
                    .segment(
                        Segment::new(true).label(t("oneclient.settings.appearance.theme.light")),
                    ),
            ))
            .child(section_header("Colors"))
            .child(color_row(
                draft,
                IconType::PaintPour,
                "Accent",
                "Primary buttons and highlights.",
                |palette| &mut palette.accent,
            ))
            .child(background_row(draft))
            .child(
                rect().child(
                    Button::new()
                        .ghost()
                        .small()
                        .on_press(move |_| more.toggle())
                        .child(
                            Icon::new(if *more.read() {
                                IconType::ChevronDown
                            } else {
                                IconType::ChevronRight
                            })
                            .size(14.),
                        )
                        .text("More colors"),
                ),
            )
            .maybe_child(more.read().then(|| {
                rect()
                    .vertical()
                    .width(Size::fill())
                    .spacing(4.)
                    .child(color_row(
                        draft,
                        IconType::Copy01,
                        "Surface",
                        "Settings rows, dialogs and menus.",
                        |palette| &mut palette.page_elevated,
                    ))
                    .child(color_row(
                        draft,
                        IconType::Square,
                        "Cards",
                        "Version, package and stat cards.",
                        |palette| &mut palette.card,
                    ))
                    .child(color_row(
                        draft,
                        IconType::Sliders04,
                        "Controls",
                        "Inputs, dropdowns and secondary buttons.",
                        |palette| &mut palette.component,
                    ))
                    .child(color_row(
                        draft,
                        IconType::ParagraphWrap,
                        "Text",
                        "Titles and body text.",
                        |palette| &mut palette.text,
                    ))
                    .child(color_row(
                        draft,
                        IconType::MessageTextSquare01,
                        "Secondary text",
                        "Descriptions, hints and muted labels.",
                        |palette| &mut palette.text_secondary,
                    ))
                    .child(border_color_row(draft))
                    .child(border_opacity_row(draft))
                    .into_element()
            }))
            .child(
                rect()
                    .horizontal()
                    .width(Size::fill())
                    .main_align(Alignment::End)
                    .spacing(8.)
                    .padding(Gaps::new(16., 0., 0., 0.))
                    .child(
                        Button::new()
                            .ghost()
                            .on_press(|_| {
                                let _ = RouterContext::get().push(Route::SettingsAppearance {});
                            })
                            .text("Discard"),
                    )
                    .child(
                        Button::new()
                            .primary()
                            .enabled(valid && !*saving.read())
                            .on_press(save)
                            .text("Save theme"),
                    ),
            )
            .into_element()
    }
}

fn color_row(
    draft: State<Theme>,
    icon: IconType,
    title: &'static str,
    description: &'static str,
    field: fn(&mut Palette) -> &mut Hex,
) -> impl IntoElement {
    let mut palette = draft.read().colors;
    let value = field(&mut palette).0;
    settings_row(
        icon,
        title,
        description,
        ColorPicker::new(value, move |picked: Color| {
            let mut draft = draft;
            *field(&mut draft.write().colors) = Hex(picked);
        })
        .into_element(),
    )
}

fn background_row(draft: State<Theme>) -> impl IntoElement {
    settings_row(
        IconType::LayoutTop,
        "Background",
        "Behind every page. Surfaces follow it.",
        ColorPicker::new(draft.read().colors.page.0, move |picked: Color| {
            let mut draft = draft;
            let palette = &mut draft.write().colors;
            let from = palette.page.0;
            let shift = |value: u8, old: u8, new: u8| {
                (i16::from(value) + i16::from(new) - i16::from(old)).clamp(0, 255) as u8
            };
            for surface in [
                &mut palette.page_elevated,
                &mut palette.card,
                &mut palette.component,
            ] {
                let c = surface.0;
                surface.0 = Color::from_argb(
                    c.a(),
                    shift(c.r(), from.r(), picked.r()),
                    shift(c.g(), from.g(), picked.g()),
                    shift(c.b(), from.b(), picked.b()),
                );
            }
            palette.page = Hex(picked);
        })
        .into_element(),
    )
}

fn border_color_row(draft: State<Theme>) -> impl IntoElement {
    let border = draft.read().colors.border.0;
    settings_row(
        IconType::Square,
        "Border color",
        "Outlines around cards, inputs and dialogs.",
        ColorPicker::new(colors::with_alpha(border, 255), move |picked: Color| {
            let mut draft = draft;
            let alpha = draft.peek().colors.border.0.a();
            draft.write().colors.border = Hex(colors::with_alpha(picked, alpha));
        })
        .into_element(),
    )
}

fn border_opacity_row(draft: State<Theme>) -> impl IntoElement {
    let border = draft.read().colors.border.0;
    let percent = u32::from(border.a()) * 100 / 255;
    let selected = BORDER_OPACITIES
        .iter()
        .min_by_key(|option| u32::from(**option).abs_diff(percent))
        .copied()
        .unwrap_or_default();
    let options = BORDER_OPACITIES.iter().map(|o| format!("{o}%")).collect();

    settings_row(
        IconType::Eye,
        "Border opacity",
        "Hovered and pressed borders get stronger from here.",
        Dropdown::new(format!("{selected}%"), options)
            .outlined()
            .on_select(move |index: usize| {
                let mut draft = draft;
                let alpha = (u32::from(BORDER_OPACITIES[index]) * 255 / 100) as u8;
                let border = draft.peek().colors.border.0;
                draft.write().colors.border = Hex(colors::with_alpha(border, alpha));
            }),
    )
}

// Horizon on iPhone (horizon/cryoxide-horizon), in rust-out/libcryoxide_horizon.a.
#include <stdbool.h>
#include <stdint.h>

/// Starts Horizon with its arguments joined by U+001F. Doesn't return while it runs.
int cryoxide_horizon_main(const char *args);
/// Whether Horizon is at its title screen.
void cryoxide_start(void);
bool cryoxide_at_title(void);
/// Touch controls: the virtual controller (bit n = Horizon's Button::ALL[n]; stick right/up
/// positive; triggers 0..1), camera drags in points, and hotbar taps.
void cryoxide_touch_pad(uint32_t buttons, float x, float y, float use, float attack);
void cryoxide_touch_look(double dx, double dy);
void cryoxide_touch_slot(uint8_t slot);
/// Whether a world is in play with nothing over it; the GUI scale and drawing size in pixels.
bool cryoxide_touch_state(uint32_t *scale, uint32_t *width, uint32_t *height);
/// A hardware keyboard key (HID usage, keyboard page) down or up, with the text it types or NULL.
void cryoxide_key(uint16_t usage, bool down, const char *text);
/// A text box in the game has the focus (the keyboard is wanted).
bool cryoxide_text_focused(void);
/// Text input context: 0 = none, 1 = in-game chat (show Send), 2 = server/title/other (show Close Keyboard).
uint32_t cryoxide_input_context(void);
/// Copies the live UTF-8 text of the currently focused text box into `buf` (NUL-terminated).
size_t cryoxide_input_text(char *buf, size_t cap);
/// Whether the player is sleeping in a bed (keyboard must not appear).
bool cryoxide_in_bed(void);
/// Live HUD telemetry for the Mod Bar: FPS and player coordinates.
bool cryoxide_hud_stats(float *fps, double *x, double *y, double *z, bool *has_pos);
/// Live presence for the Friends service: status ("menu", "singleplayer", "server") and server address.
bool cryoxide_presence_state(char *status_buf, size_t status_cap, char *server_buf, size_t server_cap);
/// Queues joining a multiplayer server directly (from Friends).
void cryoxide_join_server(const char *address);
/// Hardware mouse movement and buttons while in menus / title screen.
void cryoxide_menu_mouse_move(double dx, double dy);
void cryoxide_menu_mouse_button(uint8_t button, bool down);
/// Optimization mods bitflags (CryoRender, CryoMem, CryoDynamic, CryoTick, Cool Mode).
void cryoxide_set_optimizations(uint32_t flags);
/// Immediate heap & cache compaction (CryoMem / iOS memory warning handler).
void cryoxide_memory_purge(void);
/// Bit 1: a screen over a world; bit 2: pointer wanted (any screen); the pointer in pixels.
uint32_t cryoxide_menu_state(float *x, float *y);
/// The crosshair is on an entity (a tap hits it).
bool cryoxide_aiming_at_entity(void);
/// The mouse: movement in counts (right and down positive), buttons (0 left, 1 right,
/// 2 middle) and wheel steps (up positive).
void cryoxide_mouse_move(double dx, double dy);
void cryoxide_mouse_button(uint8_t button, bool down);
void cryoxide_mouse_wheel(double dx, double dy);
/// Signed in: Horizon joins servers as this player (UUID as hex) with this Minecraft token.
bool cryoxide_set_account(const char *name, const char *uuid, const char *token);
/// Signed out.
void cryoxide_clear_account(void);
/// First-launch setup (Setup.swift): Horizon's preparer, its Java run in the app. kind 0 is a
/// log line, 1 the fraction done, 2 the error that stopped it.
bool cryoxide_prepare(const char *root, const char *minecraft, const char *server_jar,
                      const char *output, const char *host_jar, const char *temp, int max_heap_mb,
                      void (*listener)(int kind, float fraction, const char *text));

// T380: Frame follow of the Commodore 264. The application adds the row by itself when the core's gateware has the register (mode_req.v version 4); no code of this core names it. Checked with this
// core's record: the row is on F5 Video with the other picture rows, Off at the first start, kept in the .cfg, written to the gateware at the next start; without the register there is no row.
#include "check.h"
#include "fakes.h"
#include "cores.h"
#include "boot.h"
#include "picture.h"
#include "videomode.h"
#include "menutree.h"
extern const CoreDesc c264_desc;

static int g_written = -1;
bool video_gateware_present(void) { return true; }
int video_gateware_row(void) { return 2; }
bool video_set_follow_gateware(int on) { g_written = on; return true; }              // the board's write to 0x4F02

int main()
{
    static Setting items[SETTINGS_MAX + 4]; CoreDesc ext;
    PictureEnv env = { EDID_ROW_MASK, 0, true, VID_SYS_PAL50, false, false, false };
    CHECK(!picture_extend(&c264_desc, &ext, items, &env));
    CHECK_EQ(follow_index(&ext), -1);
    env.follow = true;
    CHECK(!picture_extend(&c264_desc, &ext, items, &env));
    int fi = follow_index(&ext);
    CHECK_EQ(fi, c264_desc.nsettings + 3);                                         // after Picture, Scale and Smoothing
    if (fi < 0) { return 1; }
    const Setting &f = ext.settings[fi];
    CHECK_STR(f.key, "Frame follow"); CHECK_EQ(f.nvalues, 2); CHECK_STR(f.values[0], "Off"); CHECK_STR(f.values[1], "On"); CHECK_EQ(f.def, 0);
    const MenuGroupRoute *rt = menu_route_of(f);
    CHECK(rt != 0);
    if (rt) { CHECK_STR(rt->area, "F5"); CHECK_STR(rt->tab, "video"); }

    FakeIo io; FakeFs fs; PxRec px;
    { Settings st(ext.settings, ext.nsettings, c264_desc.store, &fs, "/usb0/cores/c264.cfg", 0);
      st.load();
      CHECK_EQ(st.value(fi), 0);
      CHECK(st.set(fi, 1));
      CHECK(st.save()); }
    Settings st(ext.settings, ext.nsettings, c264_desc.store, &fs, "/usb0/cores/c264.cfg", 0);
    st.load();
    CHECK_EQ(st.value(fi), 1);
    CoreCtx c; memset(&c, 0, sizeof(c)); c.desc = &ext; c.io = &io; c.fs = &fs; c.settings = &st;
    Video vid(c264_desc.video, &px, &io); c.video = &vid;
    picture_start(&c, VID_SYS_PAL50, VID_HDMI_1080P);
    CHECK_EQ(g_written, 1);
    follow_apply(&c, 0);
    CHECK_EQ(g_written, 0);
    DONE("test_follow");
}

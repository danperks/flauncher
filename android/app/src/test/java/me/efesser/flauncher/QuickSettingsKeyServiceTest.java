package me.efesser.flauncher;

import android.view.KeyEvent;

import org.junit.Test;

import java.util.ArrayList;
import java.util.List;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

public class QuickSettingsKeyServiceTest {

    private static class TestQuickSettingsKeyService extends QuickSettingsKeyService {
        final List<Integer> toggledKeyCodes = new ArrayList<>();

        @Override
        void handleTvButtonToggle(int keyCode) {
            toggledKeyCodes.add(keyCode);
        }
    }

    @Test
    public void isTvShortcutKey_matchesTclShortcutAndStandardTvGuideKeys() {
        assertTrue(QuickSettingsKeyService.isTvShortcutKey(QuickSettingsKeyService.KEYCODE_TCL_SHORTCUT));
        assertTrue(QuickSettingsKeyService.isTvShortcutKey(4001));
        assertTrue(QuickSettingsKeyService.isTvShortcutKey(KeyEvent.KEYCODE_GUIDE));
        assertTrue(QuickSettingsKeyService.isTvShortcutKey(KeyEvent.KEYCODE_MACRO_1));
        assertTrue(QuickSettingsKeyService.isTvShortcutKey(KeyEvent.KEYCODE_TV));
    }

    @Test
    public void isTvShortcutKey_doesNotMatchUnrelatedKeys() {
        assertFalse(QuickSettingsKeyService.isTvShortcutKey(KeyEvent.KEYCODE_DPAD_CENTER));
        assertFalse(QuickSettingsKeyService.isTvShortcutKey(KeyEvent.KEYCODE_BACK));
        assertFalse(QuickSettingsKeyService.isTvShortcutKey(KeyEvent.KEYCODE_HOME));
        assertFalse(QuickSettingsKeyService.isTvShortcutKey(KeyEvent.KEYCODE_SETTINGS));
        assertFalse(QuickSettingsKeyService.isTvShortcutKey(4062)); // TCL_NETFLIX
        assertFalse(QuickSettingsKeyService.isTvShortcutKey(4020)); // TCL_QUICK_MENU
    }

    @Test
    public void handleKeyEvent_consumesDownRepeatAndUpForAllTvShortcutKeys() {
        int[] shortcutKeys = new int[] {
                QuickSettingsKeyService.KEYCODE_TCL_SHORTCUT,
                KeyEvent.KEYCODE_GUIDE,
                KeyEvent.KEYCODE_MACRO_1,
                KeyEvent.KEYCODE_TV
        };

        for (int keyCode : shortcutKeys) {
            TestQuickSettingsKeyService service = new TestQuickSettingsKeyService();

            // Initial press consumes and triggers toggle once.
            assertTrue(service.handleKeyEvent(keyCode, KeyEvent.ACTION_DOWN, 0));
            assertEquals(1, service.toggledKeyCodes.size());
            assertEquals(Integer.valueOf(keyCode), service.toggledKeyCodes.get(0));

            // Long-press repeats are consumed without re-toggling or leaking to InputDispatcher.
            assertTrue(service.handleKeyEvent(keyCode, KeyEvent.ACTION_DOWN, 1));
            assertTrue(service.handleKeyEvent(keyCode, KeyEvent.ACTION_DOWN, 10));
            assertEquals(1, service.toggledKeyCodes.size());

            // Key release is consumed cleanly without re-toggling.
            assertTrue(service.handleKeyEvent(keyCode, KeyEvent.ACTION_UP, 0));
            assertEquals(1, service.toggledKeyCodes.size());
        }
    }

    @Test
    public void handleKeyEvent_ignoresUnrelatedKeysWhenPipNotShowing() {
        TestQuickSettingsKeyService service = new TestQuickSettingsKeyService();

        assertFalse(service.handleKeyEvent(KeyEvent.KEYCODE_DPAD_UP, KeyEvent.ACTION_DOWN, 0));
        assertFalse(service.handleKeyEvent(KeyEvent.KEYCODE_DPAD_UP, KeyEvent.ACTION_UP, 0));
        assertTrue(service.toggledKeyCodes.isEmpty());
    }

    @Test
    public void isServiceEnabledInList_matchesFullAndShortNamesCaseInsensitively() {
        String pkg = "me.efesser.flauncher";
        String cls = "me.efesser.flauncher.QuickSettingsKeyService";

        assertTrue(QuickSettingsKeyService.isServiceEnabledInList(
                pkg, cls, "me.efesser.flauncher/me.efesser.flauncher.QuickSettingsKeyService"));
        assertTrue(QuickSettingsKeyService.isServiceEnabledInList(
                pkg, cls, "me.efesser.flauncher/.QuickSettingsKeyService"));
        assertTrue(QuickSettingsKeyService.isServiceEnabledInList(
                pkg, cls, "ME.EFESSER.FLAUNCHER/.quicksettingskeyservice"));
        assertTrue(QuickSettingsKeyService.isServiceEnabledInList(
                pkg, cls, "com.other.app/.OtherService:me.efesser.flauncher/.QuickSettingsKeyService:com.third/com.third.Svc"));
        assertTrue(QuickSettingsKeyService.isServiceEnabledInList(
                pkg, cls, " : me.efesser.flauncher/me.efesser.flauncher.QuickSettingsKeyService : "));
    }

    @Test
    public void isServiceEnabledInList_rejectsMissingMalformedOrMismatchedEntries() {
        String pkg = "me.efesser.flauncher";
        String cls = "me.efesser.flauncher.QuickSettingsKeyService";

        assertFalse(QuickSettingsKeyService.isServiceEnabledInList(pkg, cls, null));
        assertFalse(QuickSettingsKeyService.isServiceEnabledInList(pkg, cls, ""));
        assertFalse(QuickSettingsKeyService.isServiceEnabledInList(null, cls, "me.efesser.flauncher/.QuickSettingsKeyService"));
        assertFalse(QuickSettingsKeyService.isServiceEnabledInList(pkg, null, "me.efesser.flauncher/.QuickSettingsKeyService"));
        assertFalse(QuickSettingsKeyService.isServiceEnabledInList(pkg, cls, "com.other.app/.QuickSettingsKeyService"));
        assertFalse(QuickSettingsKeyService.isServiceEnabledInList(pkg, cls, "me.efesser.flauncher.extra/.QuickSettingsKeyService"));
        assertFalse(QuickSettingsKeyService.isServiceEnabledInList(pkg, cls, "me.efesser.flauncher/.OtherService"));
        assertFalse(QuickSettingsKeyService.isServiceEnabledInList(pkg, cls, "me.efesser.flauncher/.QuickSettingsKeyServiceExtra"));
        assertFalse(QuickSettingsKeyService.isServiceEnabledInList(pkg, cls, "me.efesser.flauncher/"));
        assertFalse(QuickSettingsKeyService.isServiceEnabledInList(pkg, cls, "/.QuickSettingsKeyService"));
        assertFalse(QuickSettingsKeyService.isServiceEnabledInList(pkg, cls, "me.efesser.flauncher.QuickSettingsKeyService"));
    }
}

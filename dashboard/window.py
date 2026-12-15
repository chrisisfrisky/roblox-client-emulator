import ctypes
import sys
from ctypes import wintypes
from pathlib import Path

try:
    import webview
except ImportError:
    webview = None

user32 = ctypes.WinDLL("user32", use_last_error=True)
comctl32 = ctypes.WinDLL("comctl32")

LRESULT = ctypes.c_ssize_t

SUBCLASSPROC = ctypes.WINFUNCTYPE(
    LRESULT, wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM, ctypes.c_size_t, ctypes.c_size_t
)

comctl32.SetWindowSubclass.argtypes = [wintypes.HWND, SUBCLASSPROC, ctypes.c_size_t, ctypes.c_size_t]
comctl32.SetWindowSubclass.restype = wintypes.BOOL
comctl32.DefSubclassProc.argtypes = [wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM]
comctl32.DefSubclassProc.restype = LRESULT
user32.SendMessageW.argtypes = [wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM]
user32.IsZoomed.argtypes = [wintypes.HWND]
user32.IsIconic.argtypes = [wintypes.HWND]
user32.ShowWindowAsync.argtypes = [wintypes.HWND, ctypes.c_int]
user32.GetDpiForWindow.argtypes = [wintypes.HWND]
user32.GetSystemMetricsForDpi.argtypes = [ctypes.c_int, wintypes.UINT]

user32.SetWindowPos.argtypes = [
    wintypes.HWND,
    wintypes.HWND,
    ctypes.c_int,
    ctypes.c_int,
    ctypes.c_int,
    ctypes.c_int,
    wintypes.UINT,
]

WM_SIZE = 0x0005
WM_WINDOWPOSCHANGED = 0x0047
WM_NCCALCSIZE = 0x0083
WM_NCLBUTTONDOWN = 0x00A1
HTCAPTION = 2
SM_CXSIZEFRAME, SM_CYSIZEFRAME, SM_CXPADDEDBORDER, SM_SWAPBUTTON = 32, 33, 92, 23
VK_LBUTTON, VK_RBUTTON = 0x01, 0x02
SW_MAXIMIZE, SW_MINIMIZE, SW_RESTORE = 3, 6, 9
SWP_FRAMECHANGED = 0x0020 | 0x0001 | 0x0002 | 0x0004 | 0x0010
EDGES = {"top": 12, "topleft": 13, "topright": 14}


def available():
    return webview is not None


class NCCALCSIZE_PARAMS(ctypes.Structure):
    _fields_ = [("rgrc", wintypes.RECT * 3), ("lppos", ctypes.c_void_p)]


def frame(hwnd):
    dpi = user32.GetDpiForWindow(hwnd) or 96
    pad = user32.GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi)

    return (
        user32.GetSystemMetricsForDpi(SM_CXSIZEFRAME, dpi) + pad,
        user32.GetSystemMetricsForDpi(SM_CYSIZEFRAME, dpi) + pad,
    )


@SUBCLASSPROC
def no_title_bar(hwnd, msg, wparam, lparam, _id, _data):
    if msg == WM_NCCALCSIZE and wparam:
        params = NCCALCSIZE_PARAMS.from_address(lparam)
        rect = params.rgrc[0]
        fx, fy = frame(hwnd)
        rect.left += fx
        rect.right -= fx
        rect.bottom -= fy

        if user32.IsZoomed(hwnd):
            rect.top += fy

        return 0

    if msg in (WM_SIZE, WM_WINDOWPOSCHANGED) and not user32.IsZoomed(hwnd) and not user32.IsIconic(hwnd):
        forget_restore_size()

    return comctl32.DefSubclassProc(hwnd, msg, wparam, lparam)


_restore = {}


def forget_restore_size():
    form, field = _restore.get("form"), _restore.get("field")

    if form is not None and field is not None and int(field.GetValue(form)) != 0:
        from System.Windows.Forms import BoundsSpecified

        field.SetValue(form, getattr(BoundsSpecified, "None"))


def button_down():
    vk = VK_RBUTTON if user32.GetSystemMetrics(SM_SWAPBUTTON) else VK_LBUTTON
    return bool(user32.GetAsyncKeyState(vk) & 0x8000)


class Chrome:

    def __init__(self):
        self._hwnd = None
        self._window = None

    def _grab(self, hit):
        hwnd = self._hwnd

        def grab():
            if button_down():
                at = wintypes.POINT()
                user32.GetCursorPos(ctypes.byref(at))
                user32.ReleaseCapture()
                user32.SendMessageW(hwnd, WM_NCLBUTTONDOWN, hit, (at.y & 0xFFFF) << 16 | (at.x & 0xFFFF))

        if hwnd:
            from System import Action

            self._window.native.BeginInvoke(Action(grab))

    def drag(self):
        self._grab(HTCAPTION)

    def resize(self, edge):
        if edge in EDGES and not user32.IsZoomed(self._hwnd):
            self._grab(EDGES[edge])

    def minimize(self):
        if self._hwnd:
            user32.ShowWindowAsync(self._hwnd, SW_MINIMIZE)

    def toggle(self):
        if self._hwnd:
            user32.ShowWindowAsync(self._hwnd, SW_RESTORE if user32.IsZoomed(self._hwnd) else SW_MAXIMIZE)

    def close(self):
        if self._window:
            self._window.destroy()

    def state(self):
        return "max" if self._hwnd and user32.IsZoomed(self._hwnd) else "normal"


def run(url, storage):
    chrome = Chrome()

    window = webview.create_window(
        "roblox-client-emulator",
        url,
        js_api=chrome,
        width=1440,
        height=900,
        min_size=(760, 480),
        maximized=True,
        background_color="#0d0d0e",
        text_select=True,
        zoomable=True,
    )

    chrome._window = window

    def before_show(window):
        hwnd = wintypes.HWND(window.native.Handle.ToInt64())
        chrome._hwnd = hwnd
        import clr
        from System.Reflection import BindingFlags
        from System.Windows.Forms import Form

        _restore["form"] = window.native

        _restore["field"] = clr.GetClrType(Form).GetField(
            "restoredWindowBoundsSpecified", BindingFlags.NonPublic | BindingFlags.Instance
        )

        comctl32.SetWindowSubclass(hwnd, no_title_bar, 1, 0)

        if not window.maximized:
            user32.SetWindowPos(hwnd, None, 0, 0, 0, 0, SWP_FRAMECHANGED)

    window.events.before_show += before_show
    Path(storage).mkdir(parents=True, exist_ok=True)
    webview.start(gui="edgechromium", private_mode=False, storage_path=str(storage))


if __name__ == "__main__":
    run(sys.argv[1], Path(__file__).resolve().parent / ".webview")
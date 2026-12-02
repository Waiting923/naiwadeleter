"""Sprite sheets supplied by this repository; Qt coordinates are logical pixels."""
import sys
from pathlib import Path
from PyQt6.QtCore import QTimer, pyqtSignal
from PyQt6.QtGui import QPixmap
from PyQt6.QtWidgets import QLabel

LAYOUTS = dict.fromkeys(('walk', 'idle', 'look-around', 'point-file', 'eat', 'squat', 'laugh', 'run'), (4, 4))
LAYOUTS['walk'] = (4, 2)
LAYOUTS['laugh'] = (5, 5)
FRAME_INTERVALS = {'walk': 125, 'look-around': 63, 'point-file': 63,
                   'eat': 83, 'squat': 100, 'laugh': 90, 'run': 50}
DISPLAY_SIZE = (192, 208)
MOUTH_ANCHOR = (0.70, 0.25)
FRAME_SEQUENCES = {
    'point-file': list(range(3, 16)),
    'eat': list(range(13)) + [8, 9, 10, 11, 12, 11, 10, 9] * 2 + [13, 14, 15],
}


def resource_dir() -> Path:
    if getattr(sys, 'frozen', False):
        return Path(sys._MEIPASS) / 'Resources' / 'Naiwa'
    return Path(__file__).resolve().parents[1] / 'Resources' / 'Naiwa'


class Sprite(QLabel):
    finished = pyqtSignal()

    def __init__(self, parent=None):
        super().__init__(parent)
        self.setScaledContents(True)
        self.timer = QTimer(self)
        self.timer.timeout.connect(self.advance)
        self.frames = []
        self.index = 0

    def play(self, name: str, loop: bool = False):
        self.timer.stop()
        cols, rows = LAYOUTS[name]
        sheet = QPixmap(str(resource_dir() / f'naiwa-{name}.png'))
        if sheet.isNull():
            raise RuntimeError(f'无法加载奶蛙素材：{name}')
        w, h = sheet.width() // cols, sheet.height() // rows
        self.frames = [sheet.copy(c * w, r * h, w, h) for r in range(rows) for c in range(cols)]
        if name in FRAME_SEQUENCES:
            self.frames = [self.frames[index] for index in FRAME_SEQUENCES[name]]
        self.index, self.loop = 0, loop
        self.setPixmap(self.frames[0])
        self.resize(*DISPLAY_SIZE)
        self.show()
        self.timer.start(FRAME_INTERVALS.get(name, 125))

    def advance(self):
        self.index += 1
        if self.index == len(self.frames):
            if not self.loop:
                self.timer.stop()
                self.index -= 1
                self.finished.emit()
                return
            self.index = 0
        self.setPixmap(self.frames[self.index])

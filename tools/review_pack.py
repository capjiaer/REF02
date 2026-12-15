"""Make a local, video-only review copy with a short plain-text handover.

Run after motion.ps1 sprints, compare and stunts. Only the three named
renders are read. No directory scan, desktop capture, network or feedback.
"""
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile, ZIP_STORED
import json
import os
import re
import shutil
import subprocess

ROOT = Path(__file__).resolve().parents[1]
PREVIEW = ROOT / 'build' / 'preview'
MOVIES = (
    ('sprints', '跑姿同速对照', '左边是常规奔跑，右边是跑酷冲刺。相同输入下比较支撑脚、摆臂和前倾。'),
    ('compare', '高台空翻对照', '左边复现旧轨迹，右边按落差调整。比较蓝墙顶起跳到脚底首次接近地面的时间。'),
    ('stunts', '高台与特技', '连续看翻转、落地与下一步。最后一段在同一趟跑动里用 F2 切换跑姿。'),
)


def encode(folder, target):
    # Relative ASCII filenames also work with older Windows image/video builds.
    encoder = os.environ.get('FFMPEG_EXE') or shutil.which('ffmpeg')
    if not encoder:
        raise RuntimeError('Set FFMPEG_EXE to an FFmpeg build with libx264.')
    sibling = Path(encoder).with_name('ffprobe' + Path(encoder).suffix)
    probe = sibling if sibling.is_file() else shutil.which('ffprobe')
    if not probe:
        raise RuntimeError('ffprobe is required for the video checks.')
    src = folder / 'motion-lab.mp4'
    log = (folder / 'showcase.log').read_text(encoding='utf8')
    done = re.search(r'^FILM_OK frames=(\d+)', log, re.M)
    chapters = re.findall(r'^CHAPTER \d+ (\d+) (.+)$', log, re.M)
    if not done or not chapters or chapters[0][0] != '0' or 'ERROR:' in log:
        raise ValueError(f'Incomplete recording in {folder}')
    shutil.copyfile(src, target.with_name('source.mp4'))
    cwd = target.parent
    subprocess.run([encoder, '-nostdin', '-v', 'error', '-i', 'source.mp4',
                    '-map', '0:v:0', '-map_metadata', '-1', '-map_chapters', '-1',
                    '-vf', 'scale=1152:720:flags=lanczos', '-c:v', 'libx264',
                    '-preset', 'fast', '-crf', '21', '-pix_fmt', 'yuv420p',
                    '-movflags', '+faststart', target.name], cwd=cwd, check=True)
    info = json.loads(subprocess.check_output([probe, '-v', 'error', '-show_entries',
                      'stream=codec_name,width,height,nb_frames,avg_frame_rate',
                      '-of', 'json', target.name], cwd=cwd))
    stream, = info['streams']
    if (stream['codec_name'], stream['width'], stream['height'], stream['avg_frame_rate'],
            stream['nb_frames']) != ('h264', 1152, 720, '30/1', done[1]):
        raise ValueError(f'Unexpected video stream in {target.name}: {stream}')
    subprocess.run([encoder, '-nostdin', '-v', 'error', '-xerror', '-i', target.name,
                    '-map', '0:v:0', '-f', 'null', '-'], cwd=cwd, check=True)
    return [f'   {int(f) / 30:5.2f} 秒    {title}' for f, title in chapters]


def build():
    handover = (ROOT / 'docs' / '项目接续.md').read_text(encoding='utf-8-sig')
    excerpt, _ = handover.split('## 接续摘要\n', 1)[1].split('## 连上工程后\n', 1)
    lines = ['动作训练场   /   离线回看', '',
             '解压后可以单独播放任意一段。时间均从该文件开头算起。',
             '反馈时记下文件名、秒数和哪只手脚在什么动作下显得不自然。', '']
    destination = PREVIEW / '动作接续.zip'
    with TemporaryDirectory(dir=PREVIEW, prefix='review-') as temp:
        folder = Path(temp)
        archive = folder / 'review.zip'
        with ZipFile(archive, 'w', compression=ZIP_STORED) as out:
            for n, (key, title, tip) in enumerate(MOVIES, 1):
                clip = folder / f'clip-{n}.mp4'
                name = f'{n:02} {title}.mp4'
                lines.extend([name, tip, *encode(PREVIEW / key, clip), ''])
                out.write(clip, name)
            lines.extend(['新对话可复制下面的摘要', '', excerpt.strip(), '',
                          '此包只含回放和文字。继续修改或运行游戏需要连接原电脑或取得工程文件。'])
            out.writestr('00 接续摘要.txt', '\n'.join(lines).replace('\n', '\r\n').encode('utf-8-sig'))
        with ZipFile(archive) as check:
            if len(check.namelist()) != 4 or check.testzip() is not None:
                raise ValueError('Review archive verification failed.')
        archive.replace(destination)
    print('REVIEW_PACK_OK', destination, destination.stat().st_size, 'bytes')


if __name__ == '__main__':
    build()

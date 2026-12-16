"""Sagittal skin envelopes for surface transfers and forward/backward flips.

Floor and ledge coordinates change in the game. Store local offsets of the
actual fitted mesh, never coordinates of the office map. Units are mm.
"""
import numpy as np

FLIPS = {'frontflip', 'run_frontflip', 'backflip', 'run_backflip',
         'ref_044', 'ref_044_r'} | {f'ref_{i}{suffix}' for i in ('043', '061')
                                  for suffix in ('', '_r', '_flow', '_flow_r')}
CLIPS = {'ref_034', 'ref_042', 'ref_062', 'ref_063', 'ref_064'} | FLIPS
CELL = 15
LENGTH = 320  # Allow the outstretched limbs of an inverted athlete.


def profile(parts, points, support=None):
    mask = parts == 'Mannequin'
    frames = []
    contact = []
    for pose in points:
        # The donor rests on the left hand in ClimbUp_1m and on the
        # right foot in StepUp. Include the skinned fingers or toes.
        if support is not None:
            patch = pose[support] * 1000.
            contact.append([round(float(patch[:, 0].mean())),
                            int(np.floor(patch[:, 1].min())),
                            round(float(patch[:, 2].mean()))])
        yz = pose[mask, 1:] * 1000.
        bins = np.floor(yz[:, 1] / CELL).astype(int) + LENGTH // 2
        if bins.min() < 1 or bins.max() >= LENGTH-1:
            raise ValueError('Transfer exceeds fitted profile range')
        lower = np.full(LENGTH, 32000, dtype=int)
        np.minimum.at(lower, bins, np.floor(yz[:, 0]).astype(int))
        first, end = int(bins.min()), int(bins.max()) + 1
        # Fill narrow gaps between sparse vertices, such as the tip of a shoe.
        finite = np.where(lower < 32000)[0]
        section = np.interp(np.arange(first, end), finite, lower[finite])
        frames.append([int((first - LENGTH // 2)*CELL), *section.astype(int).tolist()])
    result = {'step_mm': CELL, 'frames': frames}
    if contact:
        result['support_mm'] = contact
    return result


def grip_anchors(surface, poses):
    """Find a hold where both skinned hands actually load the rim of R064.

    Positions in mm relative to the anchor line, never court coordinates.
    The lower of the two hands sets the support height. Include forearms,
    clothing-free torso and knees when excluding an obstructed depth.
    """
    candidates = []
    visible = surface.body
    for i in range(29, 40):
        xyz = surface.skin(poses[i]) * 1000.
        hands = [xyz[surface.hands[side]] for side in 'lr']
        body = xyz[visible]
        far = int(min(hand[:, 2].max() for hand in hands)) - 12
        best = None
        for distance in range(362, far, 3):
            height = int(np.floor(body[body[:, 2] >= distance-6, 1].min()))
            gaps = [v[v[:, 2] >= distance, 1].min() - height for v in hands]
            # Prefer palms reaching beyond the lip to a fingertip-only grip.
            cost = float(max(gaps)) + .03 * abs(distance-385)
            if max(gaps) <= 8. and (best is None or cost < best[0]):
                best = cost, [i, distance, height, int(np.floor(body[:, 1].min()))]
        if best is not None:
            candidates.append(best[1])
    if not candidates:
        raise ValueError("R064 needs a two-hand support sample")
    return sorted(candidates, key=lambda p: (abs(p[0]-34), p[0]))

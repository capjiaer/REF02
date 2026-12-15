"""Sagittal skin envelopes for the five REF02 surface transfers.

Floor and ledge coordinates change in the game. Store local offsets of the
actual fitted mesh, never coordinates of the office map. Units are mm.
"""
import numpy as np

CLIPS = {'ref_034', 'ref_042', 'ref_062', 'ref_063', 'ref_064'}
CELL = 15
LENGTH = 180


def profile(parts, points, support=None):
    # Horns and wing roots count. The articulated tail has its own panel
    # projection and is hidden by default. Hair is cosmetic.
    mask = np.isin(parts, ['Mannequin', 'Eyes', 'Horns', 'Wings'])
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

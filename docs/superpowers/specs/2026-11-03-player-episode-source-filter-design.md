# Player episode source filter — Design

## Intent

Make episode selection in the player immediately relevant to the episode being
played: opening the drawer defaults to that episode's source instead of showing
episodes from every source together.

## Behavior

- Every drawer open selects the current playing episode's `sourceId` and displays
  only episodes from that source.
- Keep the “全部” chip and all existing source chips available for manual browsing.
- Browsing another source does not change playback until an episode is selected.
- After selecting an episode from another source, the next drawer open defaults
  to the newly playing source. Automatic episode advancement follows the same rule.
- The subject-detail episode picker continues to default to all sources.
- If the requested source is absent from the fetched episode list, fall back to
  all episodes so the drawer remains usable.

## Approaches

- **Follow the current playing source (chosen):** initialize each drawer opening
  from the current episode. Matches the user's requested entry/playback context.
- **Remember the last browsed filter:** preserves browsing context but can reopen
  on a source unrelated to playback; not chosen.
- **Remove all-source browsing:** reduces clutter but loses the cross-source
  navigation the user explicitly wants to retain; not chosen.

## Implementation boundary

Add an optional initial source filter to `EpisodeSourceGrid`, with no filter as
the default. Initialize its local selection from that input when valid. Pass
`_currentEpisode.sourceId` from the player drawer. The drawer already unmounts
its contents when closed, so each reopening naturally initializes a fresh filter.
Update the drawer documentation to describe the new reset behavior.

This is a small UI-only change. Source fetching, playback resolution, episode
ordering, and persistent preferences require no new behavior.

## Verification

Cover default all-source behavior, valid and missing initial source filters,
manual chip switching, and reopening with a different current source using the
existing widget test patterns. Run `flutter analyze` and `flutter test`.

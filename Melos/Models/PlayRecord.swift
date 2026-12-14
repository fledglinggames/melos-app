import Foundation

/// One counted play of a track, logged for a future listening-history recap.
///
/// A play is counted once a single playback pass of a track has been heard for
/// `PlayCounter.defaultThreshold` seconds. Every pass — tapping a track, the queue
/// advancing to it, the queue looping back around to it, or the restart button — can
/// count at most once, however long the track is.
struct PlayRecord: Codable, Identifiable {
    let id: UUID

    /// The track that was played. Tracks can be renamed, deleted or re-imported later
    /// (which gives them a new ID), so the title is kept alongside.
    let trackID: UUID
    let title: String

    /// The instant the play was counted, i.e. when the listening threshold was crossed.
    /// `Date` is an absolute point in time with no time zone. It is written to disk as
    /// ISO 8601 in UTC (e.g. "2026-12-14T20:15:30Z"), so changing the phone's time zone
    /// never shifts a stored value.
    let playedAt: Date

    /// The device's IANA time zone when the play was counted (e.g. "Europe/Paris").
    /// Not needed to read `playedAt`; it only lets a recap bucket plays by *local*
    /// day/week/month if that's ever wanted instead of UTC.
    let timeZone: String

    init(
        id: UUID = UUID(),
        trackID: UUID,
        title: String,
        playedAt: Date = Date(),
        timeZone: String = TimeZone.current.identifier
    ) {
        self.id = id
        self.trackID = trackID
        self.title = title
        self.playedAt = playedAt
        self.timeZone = timeZone
    }
}

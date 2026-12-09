import AVKit
import Charts
import SwiftUI

/// The Exercises tab: the catalogue (your own exercises first), searched and filtered by body part.
/// The same list picks an exercise for a routine (`pick`).
struct ExercisesView: View {
  @Environment(GymStore.self) private var store
  var pick: ((JSON) -> Void)? = nil
  @State private var query = ""
  @State private var bodyPart: String?

  var body: some View {
    let all = Library.listed(store.S)
    let hits = Library.search(all, query, bodyPart: bodyPart)
    // Before a search: the exercises you train most, then everything.
    let yours = query.trimmingCharacters(in: .whitespaces).isEmpty && bodyPart == nil
      ? Stats.topExercises(store.S, limit: 12).compactMap { id in Catalog.shared[JS.string(id)].map(JSON.object) } : []
    List {
      if !yours.isEmpty {
        Section("Yours") { ForEach(yours, id: \.self) { row($0) } }
      }
      Section {
        ForEach(hits.prefix(300).map { JSON.object($0) }, id: \.self) { row($0) }
      } header: { if !yours.isEmpty { Text("All exercises") } } footer: {
        Text(hits.count > 300 ? "\(hits.count) exercises; the first 300 shown. Search to narrow it down." : "\(hits.count) exercises")
      }
    }
    .listStyle(.plain)
    .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search exercises")
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Menu {
          Picker("Body part", selection: $bodyPart) {
            Text("All body parts").tag(String?.none)
            ForEach(Library.bodyParts(all), id: \.self) { Text($0.capitalized).tag(String?.some($0)) }
          }
        } label: {
          Text(bodyPart.map(\.capitalized) ?? "Filter")
        }
        .accessibilityIdentifier("bodypart-filter")
      }
    }
    .accessibilityIdentifier("screen.exercises")
    .navigationTitle(pick == nil ? "Exercises" : "Add exercise")
  }

  @ViewBuilder private func row(_ ex: JSON) -> some View {
    if let pick {
      Button { pick(ex["id"] ?? .null) } label: { ExerciseRow(ex: ex) }
        .accessibilityIdentifier("pick-\(JS.string(ex["id"]))")
    } else {
      NavigationLink { ExerciseDetail(id: ex["id"] ?? .null) } label: { ExerciseRow(ex: ex) }
        .accessibilityIdentifier("exercise-\(JS.string(ex["id"]))")
    }
  }
}

/// A row: the picture, the name, body part and equipment.
struct ExerciseRow: View {
  @Environment(GymStore.self) private var store
  let ex: JSON
  var body: some View {
    HStack(spacing: 12) {
      ExerciseImage(ex: ex).frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 10))
      VStack(alignment: .leading, spacing: 2) {
        Text(Today.exerciseName(ex["id"])).foregroundStyle(.primary)
        Text([ex["bp"], ex["eq"]].compactMap { $0?.string }.filter { !$0.isEmpty }.map(\.capitalized).joined(separator: " · "))
          .font(.subheadline).foregroundStyle(.secondary)
      }
    }
    .frame(minHeight: 52)
  }
}

/// The exercise's picture: your own upload (its small poster) for a custom exercise, else the catalogue's still from
/// the server (exercises.js imgSrc); a blank tile when there is neither.
struct ExerciseImage: View {
  @Environment(GymStore.self) private var store
  let ex: JSON
  var full = false
  var body: some View {
    if let hash = Library.pictureHash(ex, poster: !full) {
      UploadedImage(hash: hash, fit: full) { placeholder }
    } else if let url = store.mediaURL("still", ex["img"]) {
      AsyncImage(url: url) { phase in
        if let image = phase.image { image.resizable().scaledToFill() } else { placeholder }
      }
    } else { placeholder }
  }
  private var placeholder: some View { Color(.tertiarySystemFill) }
}

/// A picture uploaded from the web (/api/media/<hash>), from the phone's copy or the server.
struct UploadedImage<Placeholder: View>: View {
  @Environment(GymStore.self) private var store
  let hash: String
  var fit = false
  @ViewBuilder let placeholder: Placeholder
  @State private var image: UIImage?

  var body: some View {
    Group {
      if let image {
        if fit { Image(uiImage: image).resizable().scaledToFit() } else { Image(uiImage: image).resizable().scaledToFill() }
      } else { placeholder }
    }
    .task(id: hash) { image = await store.uploadedMedia(hash).flatMap(UIImage.init(data:)) }
  }
}

/// One exercise: how it is done (your picture and notes, or the catalogue's clip), what it trains, and your sessions
/// of it. Opened from a workout (`session`: the entry's index), it starts with this session's actions and note.
struct ExerciseDetail: View {
  @Environment(GymStore.self) private var store
  let id: JSON
  var session: Int? = nil
  @State private var note = ""

  var body: some View {
    let ex: JSON = Catalog.shared[JS.string(id)].map(JSON.object) ?? .object(["id": id])
    let history = Library.history(store.S, id)
    let unit = store.doc.unit
    let entry: JSON? = session.flatMap { i in JS.arrayOf(store.active?["entries"]).dropFirst(i).first }
    List {
      Section {
        if Library.pictureHash(ex) != nil {
          ExerciseImage(ex: ex, full: true).frame(maxWidth: .infinity).listRowInsets(EdgeInsets())
        } else if let clip = store.mediaURL("clip", ex["gif"]) {
          LoopingVideo(url: clip).frame(height: 240).listRowInsets(EdgeInsets())
        } else if store.mediaURL("still", ex["img"]) != nil {
          ExerciseImage(ex: ex).frame(height: 200).listRowInsets(EdgeInsets())
        }
        if let desc = ex["desc"]?.string, !desc.isEmpty { Text(desc).accessibilityIdentifier("exercise-desc") }
      }
      if let i = session, let entry {
        Section {
          if let plan = entry["target"]?["note"]?.string, !plan.isEmpty { Text(plan) }
          Button("Add a set") { store.addSet(i) }.frame(minHeight: 44).accessibilityIdentifier("add-set-\(i)")
          if History.modeOf(WorkoutView.cfg(entry)) != "cardio" {
            Button("Add a warm-up set") { store.addWarmup(i) }.frame(minHeight: 44).accessibilityIdentifier("add-warmup-\(i)")
          }
          TextField("Note for this session", text: $note, axis: .vertical)
            .frame(minHeight: 44).accessibilityIdentifier("entry-note")
            .onAppear { note = entry["note"]?.string ?? "" }
            .onDisappear { if note != (entry["note"]?.string ?? "") { store.setNote(i, note) } }
        } header: { Text("This workout") }
      }
      Section("About") {
        if let bp = ex["bp"]?.string { LabeledContent("Body part", value: bp.capitalized) }
        if let tg = ex["tg"]?.string { LabeledContent("Target", value: tg.capitalized) }
        let sm = JS.arrayOf(ex["sm"]).compactMap(\.string)
        if !sm.isEmpty { LabeledContent("Also", value: sm.map(\.capitalized).joined(separator: ", ")) }
        if let eq = ex["eq"]?.string { LabeledContent("Equipment", value: eq.capitalized) }
      }
      if !history.isEmpty {
        Section("Your best") {
          LabeledContent("Heaviest", value: "\(Labels.num(.num(history.map(\.top).max() ?? 0))) \(unit)")
          if let best = history.compactMap(\.est).max() { LabeledContent("Estimated 1RM", value: "\(Labels.num(.num(best))) \(unit)") }
          LabeledContent("Sessions", value: "\(history.count)")
        }
        let points = history.reversed().compactMap { s -> (Date, Double)? in
          guard let e = s.est, let d = Dates.noon(s.d) else { return nil }
          return (d, e)
        }
        if points.count >= 2 {
          Section("Estimated 1RM") {
            Chart(points, id: \.0) { p in
              LineMark(x: .value("Day", p.0), y: .value("1RM", p.1)).foregroundStyle(.primary)
              PointMark(x: .value("Day", p.0), y: .value("1RM", p.1)).foregroundStyle(.primary)
            }
            .chartYScale(domain: .automatic(includesZero: false))
            .frame(height: 180)
            // One element, not one per point: each point was a target a few points wide (the hit-region audit).
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Estimated one-rep max over time")
            .accessibilityValue("from \(Labels.num(.num(points.first?.1 ?? 0))) to \(Labels.num(.num(points.last?.1 ?? 0))) \(unit)")
          }
        }
        Section("History") {
          ForEach(Array(history.prefix(50).enumerated()), id: \.offset) { _, s in
            VStack(alignment: .leading, spacing: 4) {
              HStack {
                Text(Dates.noon(s.d).map { $0.formatted(.dateTime.day().month(.abbreviated).year().locale(Locale(identifier: "en_GB"))) } ?? s.d)
                  .font(.subheadline.weight(.semibold))
                Spacer()
                Text(s.name).font(.subheadline).foregroundStyle(.secondary)
              }
              Text(s.sets.joined(separator: ", ")).font(.subheadline.monospacedDigit())
            }
            .frame(minHeight: 44)
          }
        }
      } else {
        Section { Text("Not logged yet.").foregroundStyle(.secondary) }
      }
    }
    .listStyle(.plain)
    .navigationTitle(Today.exerciseName(id))
    .navigationBarTitleDisplayMode(.inline)
    .accessibilityIdentifier("exercise-detail")
  }
}

/// The exercise's clip, muted and looping, as the web shows it.
struct LoopingVideo: UIViewControllerRepresentable {
  let url: URL
  func makeUIViewController(context: Context) -> AVPlayerViewController {
    let player = AVQueuePlayer()
    player.isMuted = true
    context.coordinator.looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
    let vc = AVPlayerViewController()
    vc.player = player
    vc.showsPlaybackControls = false
    vc.videoGravity = .resizeAspect
    player.play()
    return vc
  }
  func updateUIViewController(_ vc: AVPlayerViewController, context: Context) {}
  func makeCoordinator() -> Coordinator { Coordinator() }
  final class Coordinator { var looper: AVPlayerLooper? }
}

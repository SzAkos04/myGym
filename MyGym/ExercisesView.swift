import AVKit
import Charts
import SwiftUI

/// The exercise library: a big title, search always in view, body-part and category filters, then every exercise
/// A to Z under its letter (a search lists the best matches first). Browsing opens an exercise; with `pick` (a routine
/// or a running workout adding one) a tap picks it instead, and the exercises you train most come first.
struct ExercisesView: View {
  @Environment(GymStore.self) private var store
  var pick: ((JSON) -> Void)? = nil
  @State private var query = ""
  @State private var bodyPart: String?
  @State private var category: String?

  var body: some View {
    let all = Library.listed(store.S)
    let searching = !query.trimmingCharacters(in: .whitespaces).isEmpty
    let hits = Library.search(all, query, bodyPart: bodyPart).filter { e in category.map { e["eq"] == .string($0) } ?? true }
    let yours = pick != nil && !searching && bodyPart == nil && category == nil
      ? Stats.topExercises(store.S, limit: 8).compactMap { id in Catalog.shared[JS.string(id)].map(JSON.object) } : []
    let sorted = searching ? hits : hits.sorted { Self.name($0).localizedCaseInsensitiveCompare(Self.name($1)) == .orderedAscending }
    let letters = searching ? [:] : Dictionary(grouping: sorted) { Self.letter(Self.name($0)) }
    List {
      Section {
        HStack(spacing: 8) {
          filter(all: "Any Body Part", value: $bodyPart, options: Library.bodyParts(all), id: "bodypart-filter")
          filter(all: "Any Category", value: $category, options: Array(Set(all.compactMap { $0["eq"]?.string }.filter { !$0.isEmpty })).sorted(), id: "category-filter")
        }
        .listRowSeparator(.hidden)
      }
      if !yours.isEmpty {
        Section("Yours") { ForEach(yours, id: \.self) { row($0) } }
      }
      if searching {
        Section { ForEach(sorted.map(JSON.object), id: \.self) { row($0) } }
      } else {
        ForEach(letters.keys.sorted(), id: \.self) { l in
          Section(l) { ForEach(letters[l]!.map(JSON.object), id: \.self) { row($0) } }
        }
      }
      if hits.isEmpty { Text("No exercise matches.").foregroundStyle(.secondary) }
    }
    .listStyle(.plain)
    .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search")
    .accessibilityIdentifier("screen.exercises")
    .navigationTitle(pick == nil ? "Exercises" : "Add exercise")
    .navigationBarTitleDisplayMode(.large)
  }

  static func name(_ e: Obj) -> String { Today.exerciseName(e["id"]) }
  static func letter(_ name: String) -> String {
    let c = name.trimmingCharacters(in: .whitespaces).prefix(1).uppercased()
    return c.first?.isLetter == true ? c : "#"
  }

  /// A compact filter: its value (or "Any …") on a quiet chip, a menu of the choices.
  private func filter(all: String, value: Binding<String?>, options: [String], id: String) -> some View {
    Menu {
      Picker(all, selection: value) {
        Text(all).tag(String?.none)
        ForEach(options, id: \.self) { Text($0.capitalized).tag(String?.some($0)) }
      }
    } label: {
      Text(value.wrappedValue.map(\.capitalized) ?? all).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
        .foregroundStyle(value.wrappedValue == nil ? Color.primary : Theme.accent)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10))
    }
    .accessibilityIdentifier(id)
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

/// A row: the picture (or the name's first letter), the name, the body part.
struct ExerciseRow: View {
  let ex: JSON
  var body: some View {
    HStack(spacing: 12) {
      ExerciseImage(ex: ex).frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(Today.exerciseName(ex["id"])).font(.body.weight(.semibold)).foregroundStyle(.primary)
        if let bp = ex["bp"]?.string, !bp.isEmpty { Text(bp.capitalized).font(.subheadline).foregroundStyle(.secondary) }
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
  /// No picture: the name's first letter, big, on the quiet surface.
  private var placeholder: some View {
    Color(.tertiarySystemFill).overlay(
      Text(ExercisesView.letter(Today.exerciseName(ex["id"]))).font(full ? .largeTitle.weight(.bold) : .title2.weight(.bold)).foregroundStyle(.secondary))
  }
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
          // Why today's numbers are what they are (the progression's words), kept here off the workout's rows.
          if let why = entry["plan"]["why"]?.array, let first = why.first?.string {
            Text(WorkoutView.fill(first, why)).font(.subheadline).foregroundStyle(.secondary).accessibilityIdentifier("progression-why")
          }
          if History.modeOf(WorkoutView.cfg(entry)) != "cardio" {
            Button("Add a warm-up set") { store.addWarmup(i) }.frame(minHeight: 44).accessibilityIdentifier("add-warmup-\(i)")
          }
          TextField("Note for this session", text: $note, axis: .vertical)
            .frame(minHeight: 44).accessibilityIdentifier("entry-note")
            .onAppear { note = entry["note"]?.string ?? "" }
            // Saved as it is typed, like every set: the app can be closed or killed with this page still open.
            .onChange(of: note) { _, t in if t != (store.active.flatMap { JS.arrayOf($0["entries"]).dropFirst(i).first?["note"]?.string } ?? "") { store.setNote(i, t) } }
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
          LabeledContent("Heaviest", value: "\(Labels.num(.num(history.map(\.top).max() ?? 0), locale: .current)) \(unit)")
          if let best = history.compactMap(\.est).max() { LabeledContent("Estimated 1RM", value: "\(Labels.num(.num(best), locale: .current)) \(unit)") }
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
            .accessibilityValue("from \(Labels.num(.num(points.first?.1 ?? 0), locale: .current)) to \(Labels.num(.num(points.last?.1 ?? 0), locale: .current)) \(unit)")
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

import ComponentKit
import DatabaseKit
import SwiftUI

/// Search, filter chips, sort and fields: the simple bar above the list.
struct FilterBar: View {
  @Bindable var browser: BrowserModel
  @Environment(\.horizontalSizeClass) private var sizeClass
  @Environment(\.kitIdiom) private var idiom
  /// Narrower than the search, Add Filter and a named sort take side by side (a tablet's column between the sidebar
  /// and the inspector): the bar spilled out of the column and left no room for Add Filter.
  @State private var isNarrow = false
  @State private var addingFilter = false
  @State private var searchText = ""

  var body: some View {
    Group {
      if sizeClass == .compact || isNarrow {
        // A phone's bar, or a narrow column's, is two rows: the search alone across the first, so its scope, prompt, text, count and live
        // icon all fit (sharing a row with the filters, sort and fields it got under 50pt and its content spilled
        // out past the screen's leading edge), and the filters, sort and fields under it.
        VStack(spacing: KitMetrics.gutter) {
          if browser.engine.supportsSearch {
            search.frame(maxWidth: .infinity)
          }
          HStack(spacing: KitMetrics.gutter) {
            filters.frame(maxWidth: .infinity)
            menus
          }
        }
      } else {
        HStack(spacing: KitMetrics.gutter) {
          if browser.engine.supportsSearch {
            // Offered its width before the filters' scroll view, which takes all it is given.
            search.frame(minWidth: 180, maxWidth: 300).layoutPriority(1)
          }
          filters
          Spacer(minLength: 4)
          menus
        }
      }
    }
    .padding(.horizontal, KitMetrics.gutter)
    .padding(.vertical, 6)
    .frame(maxWidth: .infinity)
    .onGeometryChange(for: Bool.self) { [narrow = idiom.isTouch ? 620.0 : 540] in $0.size.width < narrow } action: { isNarrow = $0 }
    .onAppear { searchText = browser.request.search }
  }

  private var search: some View {
    KitSearchField(
      text: $searchText, prompt: "Search \(browser.ref.name)", scope: scope, scopes: scopes,
      status: searchStatus, count: searchCount.map { "\($0)" }
    )
    .onSubmit { commitSearch() }
    .onChange(of: searchText) { _, text in
      // Searching starts after a short pause.
      Task {
        try? await Task.sleep(for: .milliseconds(450))
        if text == searchText, text != browser.request.search { commitSearch() }
      }
    }
  }

  /// The filter chips and Add Filter, scrolling sideways when they don't fit.
  private var filters: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 6) {
        ForEach(browser.request.filters) { filter in
          FilterToken(filter.summary(category: browser.category(of: filter.field))) {
            Task { await browser.removeFilter(filter.id) }
          }
        }
        Button {
          addingFilter = true
        } label: {
          // A phone's row has room for the title only while there are no chips.
          Label("Add Filter", systemImage: "plus")
            .labelStyle(AdaptiveLabelStyle(iconOnly: sizeClass == .compact && !browser.request.filters.isEmpty))
        }
        .buttonStyle(.kit)
        .kitPopover(isPresented: $addingFilter) {
          AddFilterView(browser: browser) { filter in
            addingFilter = false
            Task { await browser.addFilter(filter) }
          }
        }
        .disabled(browser.fields.isEmpty)
      }
      .padding(.vertical, 2)
    }
  }

  @ViewBuilder private var menus: some View {
    if browser.engine.family != .wideColumn && browser.engine != .redis {
      SortMenu(browser: browser, iconOnly: sizeClass == .compact)
    }
    if browser.engine != .redis {
      FieldsMenu(browser: browser, iconOnly: sizeClass == .compact)
    }
  }

  private var scopes: [SearchScope] {
    [SearchScope(field: nil, isDocument: browser.engine.family == .document)]
      + browser.engine.searchScopes(in: browser.fields).map { SearchScope(field: $0.name) }
  }

  private var scope: Binding<SearchScope> {
    Binding(
      get: { SearchScope(field: browser.searchField, isDocument: browser.engine.family == .document) },
      set: { scope in
        browser.searchField = scope.field
        if !browser.request.search.isEmpty { Task { await browser.reload() } }
      })
  }

  /// The search's live icon: the arc while it runs, then how many matched.
  private var searchStatus: WorkStatus {
    guard !browser.request.search.isEmpty else { return .idle }
    if browser.isLoading { return .working }
    return browser.records.isEmpty ? .failed : .done
  }

  private var searchCount: String? {
    guard !browser.request.search.isEmpty, !browser.isLoading, !browser.records.isEmpty else { return nil }
    let total = browser.exactTotal ?? browser.page?.total ?? browser.records.count
    return browser.noun.count(total)
  }

  private func commitSearch() {
    browser.request.search = searchText
    Task { await browser.reload() }
  }
}

/// Where the search looks: any column, or one.
struct SearchScope: KitOption {
  var field: String?
  var isDocument = false

  var title: String { field ?? (isDocument ? "Any field" : "Any column") }

  static func == (a: Self, b: Self) -> Bool { a.field == b.field }
  func hash(into hasher: inout Hasher) { hasher.combine(field) }
}

/// Title and icon, or just the icon.
struct AdaptiveLabelStyle: LabelStyle {
  var iconOnly: Bool

  func makeBody(configuration: Configuration) -> some View {
    if iconOnly {
      IconOnlyLabelStyle().makeBody(configuration: configuration)
    } else {
      DefaultLabelStyle().makeBody(configuration: configuration)
    }
  }
}

/// Field → condition → value, in plain words.
struct AddFilterView: View {
  let browser: BrowserModel
  let onAdd: (Filter) -> Void
  @State private var field = ""
  @State private var op = FilterOp.equals
  @State private var value = ""

  private var selectedField: FieldInfo? { browser.fields.first { $0.name == field } }
  private var ops: [FilterOp] {
    selectedField.map { browser.engine.filterOps(for: $0) } ?? [.equals]
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      FormCard("Add Filter") {
        FormRow("Field", systemImage: "tablecells", hue: .gray) {
          KitPicker("Field", selection: $field, options: browser.fields.map { ($0.keyRole != nil ? "\($0.name) (key)" : "\($0.name)", $0.name) })
        }
        FormRow("Condition", systemImage: "line.3.horizontal.decrease", hue: .accent) {
          KitPicker("Condition", selection: $op, options: ops.map { ("\($0.label(for: selectedField?.category ?? .text))", $0) })
        }
        if op.needsValue {
          if selectedField?.category == .boolean {
            FormRow("Value", systemImage: "checkmark.circle", hue: .gray) {
              KitSegmented(selection: $value, options: [("true", "true"), ("false", "false")])
            }
          } else {
            FormRow(op == .inLastDays ? "Days" : "Value", systemImage: "character.cursor.ibeam", hue: .gray,
              field: TextField(op == .inLastDays ? "Days" : "Value", text: $value, prompt: Text(placeholder))
                .kitTextContent(op == .inLastDays ? .number : selectedField?.valueContent ?? .verbatim)
                .onSubmit(add))
          }
        }
      }
      if browser.engine.family == .wideColumn, let field = selectedField, field.keyRole != .partition {
        Text("Filtering on \(field.name) reads the whole table unless the partition key is filtered too.")
          .kitFont(.caption)
          .foregroundStyle(Hue.orange.text)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, 4)
      }
      HStack {
        Spacer()
        Button("Add Filter", action: add)
          .buttonStyle(.kitPrimary)
          .keyboardShortcut(.defaultAction)
          .disabled(field.isEmpty || (op.needsValue && value.isEmpty))
      }
      .controlSize(.small)
    }
    .padding(KitMetrics.gutter)
    .frame(width: 360)
    .background(.kitPanel)
    .onAppear {
      field = browser.fields.first(where: { !$0.isPrimaryKey })?.name ?? browser.fields.first?.name ?? ""
      if !ops.contains(op) { op = ops.first ?? .equals }
    }
    .onChange(of: field) {
      if !ops.contains(op) { op = ops.first ?? .equals }
      if selectedField?.category == .boolean { value = "true" }
    }
  }

  private var placeholder: String {
    switch selectedField?.category {
    case .date, .dateTime: op == .inLastDays ? "7" : "2026-10-12"
    case .integer, .decimal, .float: "100"
    default: ""
    }
  }

  private func add() {
    guard !field.isEmpty, !op.needsValue || !value.isEmpty else { return }
    onAdd(Filter(field: field, op: op, value: value))
  }
}

struct SortMenu: View {
  let browser: BrowserModel
  /// A phone's: the bar is the width of the screen, and the pills ran it past the right edge.
  var iconOnly = false

  private var label: String {
    guard let sort = browser.request.sort.first else { return String(localized: "Sort") }
    let category = browser.category(of: sort.field)
    let direction: String =
      if category.isTemporal {
        sort.ascending ? String(localized: "oldest first") : String(localized: "newest first")
      } else if category.isNumeric {
        sort.ascending ? String(localized: "lowest first") : String(localized: "highest first")
      } else { sort.ascending ? String(localized: "A to Z") : String(localized: "Z to A") }
    return "\(sort.field), \(direction)"
  }

  var body: some View {
    if iconOnly {
      // The kit's icon button: KitButtonStyle sets the label style itself.
      menu.buttonStyle(.kitIcon)
    } else {
      menu
    }
  }

  private var menu: some View {
    KitMenuButton(label, systemImage: "arrow.up.arrow.down", style: iconOnly ? .button : .pill) {
      ForEach(browser.fields) { field in
        KitSubmenu(field.name) {
          Button(field.category.isTemporal ? "Oldest First" : field.category.isNumeric ? "Lowest First" : "A to Z") {
            browser.request.sort = [SortKey(field: field.name, ascending: true)]
            Task { await browser.reload() }
          }
          Button(field.category.isTemporal ? "Newest First" : field.category.isNumeric ? "Highest First" : "Z to A") {
            browser.request.sort = [SortKey(field: field.name, ascending: false)]
            Task { await browser.reload() }
          }
        }
      }
      if !browser.request.sort.isEmpty {
        Divider()
        Button("Don't Sort") {
          browser.request.sort = []
          Task { await browser.reload() }
        }
      }
    }
  }
}

struct FieldsMenu: View {
  let browser: BrowserModel
  var iconOnly = false

  private var label: String {
    let shown = browser.fields.count - browser.request.hiddenFields.count
    return browser.request.hiddenFields.isEmpty
      ? String(localized: "Fields") : String(localized: "\(shown.formatted()) of \(browser.fields.count) fields")
  }

  var body: some View {
    if iconOnly {
      // The kit's icon button: KitButtonStyle sets the label style itself.
      menu.buttonStyle(.kitIcon)
    } else {
      menu
    }
  }

  private var menu: some View {
    KitMenuButton(label, systemImage: "eye", style: iconOnly ? .button : .pill) {
      ForEach(browser.fields) { field in
        Toggle(field.name, isOn: Binding(
          get: { !browser.request.hiddenFields.contains(field.name) },
          set: { _ in Task { await browser.toggleField(field.name) } }))
      }
      if !browser.request.hiddenFields.isEmpty {
        Divider()
        Button("Show All Fields") { Task { await browser.showAllFields() } }
      }
    }
  }
}

/// The query the simple bar wrote; editable and runnable.
struct QueryStrip: View {
  @Bindable var browser: BrowserModel

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      RichHeader(
        browser.queryIsCustom ? "Edited query" : "\(browser.engine.queryLanguage) written by the bar",
        meta: browser.queryIsCustom ? "Results replace the list below" : "Edit it to go further",
        systemImage: "chevron.left.forwardslash.chevron.right"
      ) {
        HStack(spacing: 4) {
          if browser.queryIsCustom {
            Button("Reset") { browser.resetQuery() }
              .buttonStyle(.kitPlain)
          }
          Button("Run", systemImage: "play.fill") { Task { await browser.runQuery() } }
            .buttonStyle(.kitPrimary)
            .keyboardShortcut(.return, modifiers: .command)
            .kitHelp("Run", shortcut: "⌘↩", systemImage: "play.fill")
        }
        .controlSize(.small)
      }
      CodeEditor(
        text: Binding(get: { browser.queryText }, set: { browser.editQuery($0) }), language: browser.engine.highlighting,
        completions: [])
        .frame(height: max(64, min(220, CGFloat(browser.queryText.split(separator: "\n", omittingEmptySubsequences: false).count) * 20 + 24)))
        .kitSurface(.field)
        .clipShape(RoundedRectangle(cornerRadius: KitMetrics.radius, style: .continuous))
    }
    .kitCard()
    .padding(.horizontal, KitMetrics.gutter)
    .padding(.bottom, KitMetrics.gutter)
  }
}

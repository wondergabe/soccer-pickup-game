//
//  GameFilterBar.swift
//  Game Finded
//
//  The horizontally-scrolling vibe / type / spots / distance filter chips shared by
//  the Games feed and the Nearby map, so both stay in sync off the one shared
//  GamesViewModel. Distance only appears once we have a location to measure from.
//

import SwiftUI

struct GameFilterBar: View {
    @Bindable var viewModel: GamesViewModel
    /// Leading/trailing inset so callers can align the row with their own gutters.
    var horizontalPadding: CGFloat = 16

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(GamesViewModel.ScheduleFilter.allCases) { schedule in
                    Button {
                        withAnimation {
                            viewModel.scheduleFilter = viewModel.scheduleFilter == schedule ? nil : schedule
                        }
                    } label: {
                        FilterChip(
                            title: schedule.title,
                            active: viewModel.scheduleFilter == schedule,
                            showsChevron: false
                        )
                    }
                    .buttonStyle(.plain)
                }

                Menu {
                    Picker("Vibe", selection: $viewModel.vibeFilter) {
                        Text("Any vibe").tag(Vibe?.none)
                        ForEach(Vibe.allCases) { vibe in
                            Text(vibe.title).tag(Vibe?(vibe))
                        }
                    }
                } label: {
                    FilterChip(title: viewModel.vibeFilter?.title ?? "Vibe", active: viewModel.vibeFilter != nil)
                }

                Menu {
                    Picker("Gender", selection: $viewModel.genderFilter) {
                        Text("Any").tag(String?.none)
                        Text("Co-ed").tag(String?("coed"))
                        Text("Men's").tag(String?("mens"))
                        Text("Women's").tag(String?("womens"))
                    }
                } label: {
                    FilterChip(title: viewModel.genderFilter == nil ? "Group" : genderTitle, active: viewModel.genderFilter != nil)
                }

                Button {
                    withAnimation { viewModel.spotsOnly.toggle() }
                } label: {
                    FilterChip(title: "Spots available", active: viewModel.spotsOnly, showsChevron: false)
                }
                .buttonStyle(.plain)

                Menu {
                    Picker("Distance", selection: $viewModel.radiusFilter) {
                        Text("Any distance").tag(Double?.none)
                        Text("Within 2 mi").tag(Double?(2))
                        Text("Within 5 mi").tag(Double?(5))
                        Text("Within 10 mi").tag(Double?(10))
                        Text("Within 25 mi").tag(Double?(25))
                    }
                } label: {
                    FilterChip(title: radiusTitle, active: viewModel.radiusFilter != nil)
                }
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, 10)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .onChange(of: viewModel.radiusFilter) { _, radius in
            guard radius != nil, viewModel.userLocation == nil else { return }
            Task { await viewModel.requestLocation() }
        }
    }

    private var genderTitle: String {
        switch viewModel.genderFilter {
        case "coed": "Co-ed"
        case "mens": "Men's"
        case "womens": "Women's"
        default: "Group"
        }
    }

    private var radiusTitle: String {
        guard let radius = viewModel.radiusFilter else { return "Distance" }
        return "Within \(Int(radius)) mi"
    }
}

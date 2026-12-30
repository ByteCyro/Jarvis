//
//  PermissionsView.swift
//  JARVIS
//
//  Created by Arnav Verma on 22/12/26.
//

import SwiftUI

struct PermissionsView: View {

    @StateObject private var manager = PermissionSettingsManager()

    private let accent = Color(red: 0.12, green: 0.58, blue: 1.0)

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 25) {

                    header

                    if manager.isLoading && manager.settings == nil {
                        ProgressView("Loading permissions...")
                            .tint(accent)
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .padding(40)

                    } else if let settings = manager.settings {

                        modeSection(settings)

                        customPermissionsSection(settings)

                        if settings.mode == "always_allow" {
                            warningSection
                        }

                    } else {
                        ContentUnavailableView(
                            "Permissions unavailable",
                            systemImage: "lock.slash",
                            description: Text(
                                manager.errorMessage ?? "Could not load settings."
                            )
                        )
                        .foregroundStyle(.white)
                    }

                    if let error = manager.errorMessage {
                        Text(error)
                            .font(.system(size: 11))
                            .foregroundStyle(.red)
                    }
                }
                .padding(30)
                .frame(maxWidth: 750)
                .frame(maxWidth: .infinity)
            }
        }
        .task {
            await manager.loadSettings()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "lock.shield.fill")
                    .foregroundStyle(accent)

                Text("SECURITY & PERMISSIONS")
                    .font(.system(size: 18, weight: .bold))
                    .tracking(2)
                    .foregroundStyle(.white)
            }

            Text("Control what JARVIS can access and execute.")
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.5))
        }
    }

    private func modeSection(
        _ settings: PermissionSettings
    ) -> some View {
        VStack(alignment: .leading, spacing: 15) {

            sectionTitle("PERMISSION MODE")

            modeCard(
                title: "Protected",
                subtitle: "Requires approval for write and sensitive actions.",
                icon: "shield.lefthalf.filled",
                mode: "protected",
                selected: settings.mode == "protected"
            )

            modeCard(
                title: "Always Allow",
                subtitle: "Disables approval checks for all permission categories.",
                icon: "lock.open",
                mode: "always_allow",
                selected: settings.mode == "always_allow"
            )

            modeCard(
                title: "Custom",
                subtitle: "Use your individual permission settings below.",
                icon: "slider.horizontal.3",
                mode: "custom",
                selected: settings.mode == "custom"
            )
        }
    }

    private func modeCard(
        title: String,
        subtitle: String,
        icon: String,
        mode: String,
        selected: Bool
    ) -> some View {
        Button {
            Task {
                await manager.updateMode(mode)
            }
        } label: {
            HStack(spacing: 14) {

                Image(systemName: icon)
                    .font(.system(size: 19))
                    .foregroundStyle(accent)
                    .frame(width: 35)

                VStack(alignment: .leading, spacing: 5) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)

                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.5))
                        .multilineTextAlignment(.leading)
                }

                Spacer()

                Image(
                    systemName: selected
                        ? "checkmark.circle.fill"
                        : "circle"
                )
                .foregroundStyle(selected ? accent : .white.opacity(0.3))
            }
            .padding(16)
            .background(Color.white.opacity(selected ? 0.09 : 0.035))
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .stroke(
                        selected ? accent.opacity(0.7) : .white.opacity(0.08),
                        lineWidth: 1
                    )
            }
        }
        .buttonStyle(.plain)
        .disabled(manager.isLoading)
    }

    private func customPermissionsSection(
        _ settings: PermissionSettings
    ) -> some View {
        VStack(alignment: .leading, spacing: 15) {

            sectionTitle("INDIVIDUAL PERMISSIONS")

            permissionRow(
                title: "Read",
                description: "Read-only system information and data.",
                permission: "read",
                allowed: settings.custom_allowed["read"] ?? false
            )

            permissionRow(
                title: "Write",
                description: "Modify files and change system data.",
                permission: "write",
                allowed: settings.custom_allowed["write"] ?? false
            )

            permissionRow(
                title: "Sensitive",
                description: "Actions requiring additional protection.",
                permission: "sensitive",
                allowed: settings.custom_allowed["sensitive"] ?? false
            )

            Text(
                "Individual switches take effect when Custom mode is selected."
            )
            .font(.system(size: 10))
            .foregroundStyle(.white.opacity(0.4))
        }
    }

    private func permissionRow(
        title: String,
        description: String,
        permission: String,
        allowed: Bool
    ) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text(title.uppercased())
                    .font(.system(size: 11, weight: .bold))
                    .tracking(1)
                    .foregroundStyle(.white)

                Text(description)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.5))
            }

            Spacer()

            Toggle(
                title,
                isOn: Binding(
                    get: { allowed },
                    set: { newValue in
                        Task {
                            await manager.updatePermission(
                                permission,
                                allowed: newValue
                            )
                        }
                    }
                )
            )
            .labelsHidden()
            .tint(accent)
            .disabled(manager.isLoading)
        }
        .padding(15)
        .background(Color.white.opacity(0.045))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private var warningSection: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)

            VStack(alignment: .leading, spacing: 5) {
                Text("PROTECTION DISABLED")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.orange)

                Text(
                    "Always Allow bypasses approval checks, including for sensitive actions. Protected mode is recommended."
                )
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.7))
            }
        }
        .padding(16)
        .background(Color.orange.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10, weight: .bold))
            .tracking(2)
            .foregroundStyle(accent)
    }
}

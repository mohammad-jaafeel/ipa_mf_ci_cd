Project Title: Local Headless iOS Build System (Mac-Free CI/CD Alternative)1. Objective & Problem Statement1.1 Problem StatementThe current CI/CD workflow relies entirely on cloud-hosted GitHub Actions macOS runners to compile iOS .ipa binaries. Because GitHub enforces a 10x billing multiplier on macOS environments, infrastructure usage metrics show rapid consumption of monthly cloud allotments (e.g., 163 minutes utilizing 1,630 runtime minutes). This creates an unsustainable dependency on cloud budgets for iterative testing and local releases.1.2 ObjectiveDesign, document, and provision a completely local, open-source, and hardware-agnostic iOS compilation pipeline. The system must eliminate the requirement for dedicated physical Apple hardware by virtualizing the Apple Darwin toolchain on a local Linux development host, using AI assistance (Cursor) to orchestrate and maintain the automation glue.2. Target Architecture & Scope+-------------------------------------------------------------------------+
|                          LOCAL LINUX HOST                               |
|                                                                         |
|  +-------------------------------------------------------------------+  |
|  |                        DOCKER CONTAINER                           |  |
|  |                                                                   |  |
|  |  +---------------------------+     +---------------------------+  |  |
|  |  |    QEMU / KVM LAYER       |     |     PERSISTENT STORAGE    |  |  |
|  |  | (Near-Native CPU Compute) |     |  (External APFS VM Disk)  |  |  |
|  |  +--------------+------------+     +-------------+-------------+  |  |
|  |                 |                                |                |  |
|  |                 v                                v                |  |
|  |  +-------------------------------------------------------------+  |  |
|  |  |                     macOS GUEST INSTANCE                    |  |  |
|  |  |           (Headless Command-Line Toolchain Only)            |  |  |
|  |  |                                                             |  |  |
|  |  |  +--------------------+  +--------------------+             |  |  |
|  |  |  |  Xcode CLI Tools   |  | Fastlane Match     |             |  |  |
|  |  |  |  (`xcodebuild`)    |  | (Cert Management)  |             |  |  |
|  |  |  +--------------------+  +--------------------+             |  |  |
|  |  +-------------------------------------------------------------+  |  |
|  +-------------------------------------------------------------------+  |
+-------------------------------------------------------------------------+
2.1 In ScopeVirtualizing macOS (Sonoma or newer) via QEMU and KVM inside a Docker environment on a local Linux host.Headless interaction with the guest OS via exposed SSH channels.Automated provisioning of Xcode Command Line Tools, provisioning profiles, and cryptographic certificates.Orchestration scripting optimized for compatibility with Cursor (Agent/Composer mode) for rapid code generation and log debugging.2.2 Out of ScopeNative GPU acceleration or physical hardware pass-through inside the container (unnecessary for headless compilation).Production distribution directly to the public iOS App Store from this specific local machine (retains TestFlight/Ad-Hoc local testing as prime targets).3. System Requirements3.1 Functional RequirementsIDRequirementDescriptionFR-1Hardware VirtualizationThe system must execute compilation tasks utilizing near-native host CPU virtualization via the Linux /dev/kvm interface.FR-2State PersistenceVirtual machine states, downloaded iOS SDKs, and build caches must persist outside the container life cycle using an external host volume.FR-3Headless OrchestrationAll compilation triggers (xcodebuild), dependency management, and asset packaging must run entirely over non-interactive SSH connections.FR-4Automated Keychain UnlockCompilation scripts must cleanly handle non-interactive unlocking of the macOS login keychain to allow code signing over SSH.3.2 Non-Functional RequirementsPerformance: iOS compilation runtimes must not exceed 2.5x the duration of a native GitHub Actions hosted runner execution.Storage Allocation: The local host must allocate a minimum of 64GB to 100GB of dedicated high-speed storage (NVMe SSD preferred) to support the virtualized APFS filesystem and build caches.Maintainability: All configuration properties, plist templates, and build runner sequences must be explicitly written out as modular source files to ensure compatibility with Cursor's multi-file refactoring engines.4. Implementation Phase & Cursor Execution PlanThe execution phase relies heavily on handing off structured files and automation layers to Cursor.                                 CURSOR AUTOMATION LOOP
                     +--------------------------------------------+
                     |                                            |
                     v                                            |
+--------------------+----+      +---------------------------+    | (Pipes Logs)
|     PHASE 1: HOST       |      |      PHASE 2: GUEST       |    |
| Provision Environment   +----->+ Configure App Toolchain   +----+
|  - Verify KVM Driver    |      |  - Build Script Engine    |    |
|  - Spin Docker Container|      |  - Code Signing Config    |    |
+-------------------------+      +---------------------------+    |
                                                                  |
                     +--------------------------------------------+
                     |
                     v
         +-----------+-----------+
         |     PHASE 3: RUN      |
         | Local `.ipa` Generated|
         +-----------------------+
Phase 1: Environment Provisioning (Host Side)Action: Initialize the host configurations, verify KVM readiness, and run the persistent container sequence mapping to local storage directories.Artifact: Dedicated local build storage block (~/docker-osx-storage/mac_hdd_ng.img).Phase 2: Configuration & Toolchain Assembly (Guest Side)Action: Use Cursor to construct the foundational automation code. This phase targets script creation for handling the target code signatures, certificates, and the multi-step xcodebuild compilation processes.Artifacts: build-ios-local.sh, exportOptions.plist, and Fastfile.Phase 3: Execution Loop & DebuggingAction: Run the automated build toolchain over SSH. If the compilation process crashes due to missing configuration values or framework incompatibilities, the standard output/error dump is piped into the Cursor chat module for immediate correction and automated code fixes.5. Security, Constraints & Risk MitigationApple EULA Compliance: Running macOS on non-Apple branded hardware violates Apple's End User License Agreement (EULA).Mitigation: This architecture is strictly restricted to private, local development and testing environments, bypassing cloud multi-tenant deployment rules.Code-Signing Lockouts: Connecting to macOS over SSH prevents interactive UI authorization prompts when accessing code-signing certificates.Mitigation: The build scripts must proactively execute security unlock-keychain -p  before triggering an archive build, completely neutralizing the blocking security prompt.The Dependency Update Tax: Updating underlying UI frameworks can break native iOS modules or demand upgraded versions of Xcode and the iOS SDK.Mitigation: Maintain separate project configurations. Leverage Cursor to swiftly parse framework change logs and patch local build configurations without forcing full system re-installations.

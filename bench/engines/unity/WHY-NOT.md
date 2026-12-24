<!-- Copyright 2026 Hopline Private Limited -->
<!-- SPDX-License-Identifier: AGPL-3.0-or-later -->

# Why Unity is not measured

This is the spike for issue #37 (A-29 in [spec 0012](../../../specs/0012-benchmarks.md#open-questions)). It draws only on Unity's published terms and documentation, read on 2026-12-24. Unity stays "not measured", with no port, until the owner makes the decisions [at the end](#decisions-left-to-the-owner).

## Answers

| Question | Answer |
|---|---|
| Do Unity's terms restrict benchmarking and publishing the results? | **Yes.** The Terms of Service forbid using Unity, or performance data from it, "for competitive analysis (including benchmark testing)" to "gain any competitive advantage". They also forbid publishing a Project connected with a competing product. Both restrictions lift only with Unity's written permission. ([Blockers 1 and 2](#1-the-terms-forbid-benchmark-testing-for-competitive-analysis)) |
| Can Unity 6.3 LTS be installed and activated headless on Linux under Personal? | Only after someone creates a Unity account and accepts Unity's terms for Hopline. The STOP condition leaves that to the owner. The Editor's own batchmode activation does not cover Personal. Unity's separate CLI documents a Personal activation from the terminal, after a browser sign-in. Not tested. ([Blocker 3](#3-installing-and-activating-need-an-account-and-a-binding-acceptance), [activation](#headless-personal-activation-on-linux)) |
| Can a Linux player be built in CI-like conditions? | Not in a container. Unity supports the 6.3 Editor only on workstations and laptops, "without emulation, container or compatibility layer". Its container Editor starts at 6000.7 and needs a floating licence server. Build Server is closed to Personal. That leaves a bare-metal Ubuntu machine with a Personal seat, such as the A-34 bench runner. ([builds](#linux-player-builds-in-ci-like-conditions)) |
| Does the Personal splash screen affect startup time? | Not if the port turns it off, which Personal has been allowed to do since Unity 6. Left on, it would add seconds. ([splash](#the-personal-splash-screen)) |

## What the spike did and did not do

It read the pages listed under [Sources](#sources). It did not create a Unity account, download or run the Hub, the Unity CLI or the Editor, or accept any terms. Nothing was tried on a machine: the activation and build findings are what Unity's documentation says.

Each finding below gives the quoted text first, then our reading of it. The readings are not legal advice.

## Blockers

### 1. The terms forbid benchmark testing for competitive analysis

**What the terms say.** The [Unity Terms of Service](https://unity.com/legal/terms-of-service) (last updated November 16, 2026), section 17.2 "Use Restrictions", opens:

> Except as expressly authorized by these Terms (including any Commercial Terms or Additional Terms), Policies, Documentation or as otherwise expressly permitted in writing by Unity, you will not (and will not authorize, encourage or cooperate with any third party to):

Item (q) of that list:

> (q) Use the Offerings, any data created by or derived from the use of the Offerings, or any Product Data for competitive analysis (including benchmark testing) to create, train or improve (directly or indirectly) a product or service that substantially replicates any Unity Offering, or to acquire any technical specifications or gain any competitive advantage;

Section 26 defines the data, and counts players as Software, so a built Unity player is an Offering:

> "Product Data" means the technical, performance, and operational data and information generated through or derived from the operation of, access to, and/or use of, any Offerings, including Reporting Data and any data the Offerings generate in the course of their operation, but excluding User Content, User Data, and Project Materials.

> “Software” means software or similar materials, including any Mobile Apps, modules, components, features and functions, and any runtime libraries, players, or other runtime components intended for incorporation into or distribution with Projects, made available by or for Unity, whether made available for free, as part of a subscription, as an update or upgrade, for a fee or any other basis.

Breaching the list ends the licence (section 17.2):

> Your breach of this “Use Restrictions” section shall immediately and without further action terminate the rights granted under these Terms and any applicable Additional Terms.

**Our reading.** The tick, frame, startup and size numbers of a Unity build are Product Data. Spec 0012 exists to compare mimesis, a competing engine, with Unity and to publish the charts, which is competitive analysis by benchmark testing to gain a competitive advantage. The clause's last limb does not depend on whether mimesis "substantially replicates" Unity. The clause restricts the *use*, so it covers running the comparison at all, not only publishing it.

**To unblock:** written permission from Unity (the "expressly permitted in writing by Unity" carve-out above), or Commercial Terms with Unity that allow it.

### 2. The terms forbid publishing a Project connected with a competing product

**What the terms say.** Section 17.2, item (p):

> (p) Create, develop, distribute, publish or attempt any of the same, any Project in connection with any product or service that is similar to or competes with, any Offering or that copies any ideas, features, functions, or graphics of any Offering without a separate grant of rights from Unity or otherwise provided for in the applicable Additional Terms;

Section 26:

> “Project” means all results, applications (including content contained therein), work product, designs, prototypes or other items created or generated by or through any use of any Offering, including any products, parts or services based on or using such results, work product, designs, prototypes or other items.

**Our reading.** The Unity port of the racer slice is a Project, and so are its "results", the benchmark numbers. Spec 0012 says ports "are published", and this port exists only to set Unity against mimesis, which competes with the Unity Editor and Runtime.

**To unblock:** the same as blocker 1, a separate grant of rights from Unity.

### 3. Installing and activating need an account and a binding acceptance

**What the terms say.** Terms of Service, section 2 "Acceptance":

> By accepting these Terms during your account registration, your Purchase process, or while using the Offerings (including access, enablement or utilization based on a “free,” “evaluation,” or “trial” basis), you accept and agree to these Terms and to be a party to this binding contract. If you do not agree to these Terms, you may not Purchase or use our Offerings.

> You agree to these Terms on behalf of the company or other legal entity for which you are acting (for example, as an employee or contractor) or, if you are not acting on behalf of a company or other legal entity, on behalf of yourself as an individual.

Section 5 "Your Account":

> To access and/or use most Offerings, you must register for a “Unity Account”.

The [Unity Editor Software Terms](https://unity.com/legal/editor-terms-of-service/software) (last updated November 16, 2026) add to these:

> These terms (the “Software Terms”) govern your use of the Unity Editor, including pursuant to a Unity Plan, and supplement the Unity Terms of Service.

Every documented install route includes an acceptance step. The [Hub licence page](https://docs.unity.com/en-us/hub/manage-license), for Personal:

> If you use the Unity Personal plan, sign in to the Unity Hub to automatically activate your license.

> Select Agree and get personal edition license.

The [Unity CLI announcement](https://unity.com/blog/meet-the-unity-cli) (July 20, 2026), for unattended installs:

> unity install 6000.2.10f1 -m android ios --accept-eula --yes

Section 24.4 sets the law that the acceptance brings with it:

> The governing law of these Terms will be the substantive laws of the State of California without regard to its conflicts of law principles.

**Our reading.** There is no route to a working Editor that skips the account and the acceptance, and the acceptance binds Hopline Private Limited, including the arbitration clause in section 24.4. The issue's STOP condition leaves this to the owner, so the spike stopped here.

### 4. Using Personal is a statement about Hopline's finances

**What the terms say.** Editor Software Terms, section 1.1:

> The Financial Threshold for Unity Personal is $200,000 USD for the most recent twelve (12) month period. To be Tier Eligible to use Unity Personal, your Total Finances may not exceed $200,000 USD. If your Total Finances exceed $200,000 USD you may not use Unity Personal at all, even for internal projects or prototyping.

> If you are a legal entity using the Unity Software, then your Total Finances are: (a) if you are providing services to a third party, your customers’ or clients’ gross revenues and/or funding (no matter what the source); or (b) if you are not providing services to a third party, your aggregate gross revenues and funding.

> By using the Unity Software, you represent and warrant that you are Tier Eligible to use the tier of Unity Software you are using and those being used on your behalf.

**Our reading.** Only the owner knows whether Hopline qualifies. If it doesn't, the port needs Unity Pro, which is under the same Terms of Service, so blockers 1 to 3 still apply.

## Tooling findings

These matter only once the blockers are lifted.

### Headless Personal activation on Linux

**What the docs say.** The 6000.3 manual, [Manage your license through the command line](https://docs.unity.com/en-us/engine/6000.3/manual/get-started/install-and-upgrade/licenses-and-activation/managing-your-unity-license):

> The following procedures don’t apply to Unity Personal. To activate a license for Unity Personal, log in to the Unity Hub. To return a Personal license, log out of the Unity Hub.

The 6000.3 [License activation methods](https://docs.unity.com/en-us/engine/6000.3/manual/get-started/install-and-upgrade/licenses-and-activation/license-activation-methods) page:

> Note: For Unity Personal, the Unity Hub is the only method for activating and returning licences.

The 6000.3 [Editor command line arguments](https://docs.unity.com/en-us/engine/6000.3/manual/unity-editor/command-line-arguments/editor) describe `-serial` as follows:

> Activate your paid Unity license.

The Unity CLI, a separate `unity` binary from Unity, added Personal activation in its [June 2026 release notes](https://docs.unity.com/en-us/unity-cli/release-notes/2026/june):

> Added `unity license activate` to activate licenses through serial, Personal, floating, offline file, or offline request workflows.

Its [reference](https://docs.unity.com/en-us/unity-cli/reference/accounts-licenses-cloud-commands) says `unity auth login` "Opens a browser-based sign-in flow". For CI, [Use the Unity CLI](https://docs.unity.com/en-us/unity-cli/use-unity-cli) offers service accounts:

> For unattended workflows such as CI pipelines and build agents, you can authenticate with a service account.

**Our reading.** The 6.3 Editor cannot activate Personal by itself in batchmode, because `-serial` needs a paid serial. The Unity CLI documents Personal activation from a terminal once a Unity account is signed in, so headless activation looks possible on paper. Neither the CLI docs nor the [service account page](https://docs.unity.com/en-us/cloud/accounts/create-service-account) say whether a service account can hold a Personal Editor licence. The CLI's own Personal path still needs blocker 3's account and acceptance. Not tested.

### Linux player builds in CI-like conditions

**What the docs say.** [System requirements for Unity 6.3](https://docs.unity.com/en-us/engine/6000.3/manual/get-started/install-and-upgrade/getting-started-installing-unity/system-requirements) (last updated 2026-12-05):

> For all operating systems, the Unity Editor is supported on workstations or laptop form factors running without emulation, container or compatibility layer.

It lists the Linux Editor as Ubuntu 22.04 or 24.04 on x64, with a "Gnome desktop environment running on top of X11 or Wayland windowing system". The Linux player has the same Ubuntu and GNOME requirements, and:

> For all operating systems, the Unity Player is supported on workstations, laptop or tablet form factors, running without emulation, container or compatibility layer.

The [command line arguments](https://docs.unity.com/en-us/engine/6000.3/manual/unity-editor/command-line-arguments/editor) include `-buildLinux64Player <pathname>` ("Build a 64-bit standalone Linux player") and `-nographics`:

> When you run this in batch mode, Unity doesn't initialize the graphics device. You can then run automated workflows on machines that don't have a GPU.

Unity's container route, from the [CLI editor and project commands](https://docs.unity.com/en-us/unity-cli/reference/editor-project-commands):

> Use Unity 6000.7 or later. Earlier versions have no Headless Editor that runs in the container.

> A serial or a named-user license doesn't work in a container, so each job stops in its first step when the variable is empty.

Build Server, from the Editor Software Terms, section 2.5:

> You may not use Unity Build Server with the Unity Personal tier of the Unity Software.

**Our reading.** Under Personal, 6.3 has no supported container or build-server route. The remaining option is a bare-metal Ubuntu 22.04 or 24.04 x86-64 machine with a Personal seat activated on it, which is what the A-34 bench runner would be. Unity documents `-batchmode -nographics` builds, but its supported configuration assumes a GNOME desktop, so a desktop-less runner is outside what Unity lists as supported. Spec 0012 already rules out CI runners for published numbers.

### The Personal splash screen

**What the docs say.** Unity Support, [How do I remove the Splash Screen from my build?](https://support.unity.com/hc/en-us/articles/212165803-How-do-I-remove-the-Splash-Screen-from-my-build):

> Unity Personal Plan users are unable to remove the Unity Splash Screen or Unity Logo from projects built in Editor versions prior to Unity 6.

> If you have a Pro, Enterprise, Industry, existing Unity Plus* license, or you have a Personal license and your build is in Unity 6, you can remove the Unity Splash Screen by following the below steps:

The 6000.3 [Linux Player settings](https://docs.unity.com/en-us/engine/6000.3/manual/platform-specific/linux/player-settings) list "Show Splash Screen" ("Enable or disable the splash screen.") with no plan restriction, give each logo "a value between 2 and 10 seconds", and add:

> The splash screen remains on screen for an additional 0.5 seconds before fading out.

**Our reading.** The splash screen is not a blocker. A port would set `PlayerSettings.SplashScreen.show = false` in its build script and record that in `VERSION`. If left on, it would add seconds to `run.sh --startup` and swamp the measurement.

## Conditions a port would have to meet

If the owner lifts the blockers, these terms also shape how a port runs.

- **Automated callers go through the Unity CLI.** Terms of Service, section 17.2:

  > (ff) Access, invoke, query, instruct or otherwise interact with any Offering (or cause any Offering to be accessed, invoked, queried or instructed) by means of any AI agent, autonomous or semi-autonomous software system, large language model, command line interface, model-context-protocol (MCP) client or server, agentic framework, or any other automated, machine or non-human caller, unless such access is via Authorized Agentic Access.

  Section 26 says of Authorized Agentic Access: "agents and other automated callers that you operate are authorized for access through the Unity command line interface". Our reading: the bench workflow, and any Ergane agent that touches Unity, would call the `unity` CLI rather than the Editor binary directly. Under section 5, Hopline answers for those agents ("You are responsible for anyone (including, for clarity, any AI agent, ...").
- **One seat, one computer at a time.** Editor Software Terms, section 2.8: "you (or your Authorized User) may only use the Unity Editor on one computer at any given time per seat, with no more than three (3) concurrent instances of the Unity Editor on that computer".
- **The splash screen is off**, as above.
- **The port follows spec 0012**: a C# struct array in a MonoBehaviour, `FixedUpdate` at 1/60, `Time.captureFramerate = 60`, `-batchmode -nographics` for track S.

## Decisions left to the owner

1. **Benchmark and publication permission.** Ask Unity for written permission to benchmark Unity against mimesis and to publish the results and the port (blockers 1 and 2), or get counsel's written view that section 17.2 (p) and (q) do not apply. Without one of these, Unity stays "not measured", whatever the answers to the decisions below.
2. **Accepting Unity's terms.** Decide whether Hopline Private Limited accepts the Unity Terms of Service and the Editor Software Terms, including California law, arbitration and termination on breach, and who accepts them on its behalf (blocker 3).
3. **Plan tier.** Confirm that Hopline's aggregate gross revenue and funding over the last 12 months is at most US$200,000, so Personal applies, or choose Unity Pro (blocker 4).
4. **Account and activation.** Create the Unity account yourself, not through an agent. Then, on the bench runner, install the Unity CLI and 6000.3 with Linux build support, sign in, and run `unity license activate` for Personal. That install is where the Editor terms are accepted.
5. **Agents and Unity.** Decide whether agents may drive Unity at all. If they may, only through the Unity CLI (section 17.2 (ff)).

Once 1 to 4 are settled, file a new issue for the port.

## Sources

All read on 2026-12-24. "Page date" is the date the page gives for itself, where it gives one.

| Page | What it settles | Page date |
|---|---|---|
| [Unity Terms of Service](https://unity.com/legal/terms-of-service) | Acceptance (s. 2), account (s. 5), use restrictions (s. 17.2 (p), (q), (ff)), governing law (s. 24.4), definitions (s. 26) | 2026-11-16 |
| [Unity Editor Software Terms](https://unity.com/legal/editor-terms-of-service/software) | Personal threshold (s. 1.1), Build Server excludes Personal (s. 2.5), seats (s. 2.8) | 2026-11-16 |
| [Unity Personal](https://unity.com/products/unity-personal) | Personal eligibility as marketed: "less than $200K USD of revenue and funds raised in the last 12 months" | none given |
| [Unity 6 releases and support](https://unity.com/releases/unity-6/support) | 6.3 is the current LTS: "Unity 6.3 LTS is supported until December 2027" | none given |
| [Manage your license through the command line (6000.3)](https://docs.unity.com/en-us/engine/6000.3/manual/get-started/install-and-upgrade/licenses-and-activation/managing-your-unity-license) | Editor command-line activation excludes Personal | none given |
| [License activation methods (6000.3)](https://docs.unity.com/en-us/engine/6000.3/manual/get-started/install-and-upgrade/licenses-and-activation/license-activation-methods) | Hub is the only Personal route in the Editor docs; manual activation excludes Personal | none given |
| [Editor command line arguments (6000.3)](https://docs.unity.com/en-us/engine/6000.3/manual/unity-editor/command-line-arguments/editor) | `-serial`, `-batchmode`, `-nographics`, `-buildLinux64Player` | none given |
| [Hub: manage licenses](https://docs.unity.com/en-us/hub/manage-license) | Personal activation by sign-in; "Agree and get personal edition license" | none given |
| [Meet the Unity CLI](https://unity.com/blog/meet-the-unity-cli) | `--accept-eula` for unattended installs | 2026-07-20 |
| [The Unity CLI 1.0 is here](https://unity.com/the-unity-cli-1.0-is-here) | Build Server now covers agents; a Linux container Editor is announced for later | 2026-11-17 |
| [Unity CLI release notes, June 2026](https://docs.unity.com/en-us/unity-cli/release-notes/2026/june) | `unity license activate` supports Personal | 2026-11-12 |
| [Unity CLI account and license commands](https://docs.unity.com/en-us/unity-cli/reference/accounts-licenses-cloud-commands) | `unity auth login` is a browser sign-in | none given |
| [Use the Unity CLI](https://docs.unity.com/en-us/unity-cli/use-unity-cli) | Service-account sign-in for CI | none given |
| [Unity CLI editor and project commands](https://docs.unity.com/en-us/unity-cli/reference/editor-project-commands) | Container Editor needs 6000.7+ and a floating licence server | none given |
| [Service accounts](https://docs.unity.com/en-us/cloud/accounts/create-service-account) | Says nothing about Editor licences for service accounts | none given |
| [System requirements (6000.3)](https://docs.unity.com/en-us/engine/6000.3/manual/get-started/install-and-upgrade/getting-started-installing-unity/system-requirements) | Linux Editor and player support; no containers or emulation | 2026-12-05 |
| [Linux Player settings (6000.3)](https://docs.unity.com/en-us/engine/6000.3/manual/platform-specific/linux/player-settings) | Splash toggle and durations | none given |
| [How do I remove the Splash Screen from my build?](https://support.unity.com/hc/en-us/articles/212165803-How-do-I-remove-the-Splash-Screen-from-my-build) | Personal may remove the splash from Unity 6 | none given |

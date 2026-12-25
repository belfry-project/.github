# Belfry

**Belfry** is a community continuation of [AWX](https://github.com/ansible/awx): a web UI, REST API and task engine for running Ansible automation at scale, together with a Kubernetes operator to deploy it.

Upstream AWX releases have been paused since version 2.19.1 (July 2024). Belfry aims to keep a working, regularly released, fully open distribution available, built and hosted entirely on GitHub.

> **Coming from AWX 24.6.1? [Read what changes](https://belfry-project.github.io/docs/changes-since-awx/)**: what you gain, what works differently, what is missing, and what to do before you move.

> **Belfry 1.4.1 is released** ([release notes](https://github.com/belfry-project/belfry/releases/tag/1.4.1)), with important security fixes, login through Okta, Microsoft Entra ID, OpenID Connect and SAML, API tokens, and your old login settings and tokens kept when you migrate. Please read the [upgrade notes](https://belfry-project.github.io/docs/upgrade/#upgrade-141). [Install it](https://belfry-project.github.io/docs/install/), [upgrade](https://belfry-project.github.io/docs/upgrade/) or [migrate from AWX 24.6.1](https://belfry-project.github.io/docs/migrate/).

**[Documentation →](https://belfry-project.github.io/docs/)**: installing Belfry on Kubernetes, [migrating from AWX](https://belfry-project.github.io/docs/migrate/), backups, execution environments, and the [operator](https://belfry-project.github.io/docs/operator/) and [API](https://belfry-project.github.io/docs/belfry/) reference.

**[Belfry vs AWX →](https://belfry-project.github.io/)**: what Belfry changes compared with the last AWX release, with component versions, support status and links to every change.

## The name

A *belfry* is the bell tower of a building: the place from which a bell signals and coordinates everything around it, much like an automation controller coordinates the hosts it manages.

The name is also a nod to where this software comes from. AWX was open-sourced by Red Hat in 2017 as the upstream project of **Ansible Tower**, later part of Red Hat Ansible Automation Platform. Belfry continues that line, and the tower is still in the name.

Belfry was started in November 2026, after upstream AWX releases had been paused for more than two years, to keep a community-maintained, openly released version available.

## Repositories

| Repository | Description | Based on |
|---|---|---|
| [belfry](https://github.com/belfry-project/belfry) | Core application: REST API, task engine, Ansible collection and CLI | [ansible/awx](https://github.com/ansible/awx) |
| [belfry-operator](https://github.com/belfry-project/belfry-operator) | Kubernetes operator to deploy and manage Belfry | [ansible/awx-operator](https://github.com/ansible/awx-operator) |
| [belfry-ee](https://github.com/belfry-project/belfry-ee) | Default execution environment image | [ansible/awx-ee](https://github.com/ansible/awx-ee) |
| [belfry-ui](https://github.com/belfry-project/belfry-ui) | Web user interface | [ansible/ansible-ui](https://github.com/ansible/ansible-ui) |
| [helm-charts](https://github.com/belfry-project/helm-charts) | Helm chart for the operator | [ansible-community/awx-operator-helm](https://github.com/ansible-community/awx-operator-helm) |
| [image-mirror](https://github.com/belfry-project/image-mirror) | Mirrors third-party container images to `ghcr.io/belfry-project` | — |

## Where things will live

- **Container images:** `ghcr.io/belfry-project/*`
- **Documentation:** [belfry-project.github.io/docs](https://belfry-project.github.io/docs/) (GitHub Pages)
- **Helm charts:** GitHub Pages
- **Ansible collection and CLI:** GitHub Releases

## Credits and trademarks

Belfry builds on the work of the AWX, AWX Operator and Ansible UI contributors, and keeps their full commit history and licenses.

Belfry is an independent project. It is not affiliated with, endorsed by or sponsored by Red Hat, Inc. or the Ansible project. AWX, Ansible and Ansible Tower are trademarks of Red Hat, Inc.

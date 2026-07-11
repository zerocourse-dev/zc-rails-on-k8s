# Kubernetes vs Kamal — Deployment Notes

The checkpoint asks you to compare deploying this Rails stack on Kubernetes
against deploying it with Kamal. Replace the prompts below with your own
analysis, grounded in the chart you actually built.

## What Kubernetes makes easy (and what it costs)

<!-- TODO: self-healing, rolling updates, horizontal scaling, declarative
state — and the price: cluster ops, YAML surface area, networking. -->

## What Kamal makes easy (and where it stops)

<!-- TODO: one command to a running app on plain VMs, no control plane —
and where it runs out of road (multi-service orchestration, autoscaling). -->

## Stateful services

<!-- TODO: how Postgres differs between the two — StatefulSet +
volumeClaimTemplates here vs an accessory/host on Kamal. -->

## Your call

<!-- TODO: for a small team shipping one Rails app, which would you pick
and why? When does the Kubernetes complexity start to pay for itself? -->

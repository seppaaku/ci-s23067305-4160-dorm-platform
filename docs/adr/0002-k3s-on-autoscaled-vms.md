# ADR-0002: k3s on autoscaled VMs instead of EKS

## Context
The variant requires k3s on autoscaled VMs. Learner Lab has limited credits and does not allow creating IAM roles.

## Decision
One k3s server VM plus agent VMs in an Auto Scaling group (min 2, two zones). Agents join at boot with a token from Secrets Manager.

## Alternatives
Amazon EKS (~$73/month for the control plane alone); fixed set of VMs without autoscaling.

## Consequences
Nodes scale with CPU load at low cost. The single k3s server is a single point of failure for the control plane; production would use three servers.

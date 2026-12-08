# ADR-0001: Single NAT Gateway

## Context
Private app and db subnets in two zones need outbound internet (packages, ECR, AWS APIs). Monthly budget is $25.

## Decision
One NAT Gateway in us-east-1a, shared by both zones.

## Alternatives
One NAT Gateway per zone (~$33/month more); NAT instance on EC2.

## Consequences
Lower cost. If us-east-1a fails, private subnets lose outbound internet; user traffic through the ALB still works.

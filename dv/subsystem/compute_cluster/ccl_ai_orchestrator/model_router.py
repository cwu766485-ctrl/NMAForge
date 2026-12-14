#!/usr/bin/env python3
"""Risk-based model routing for verification orchestration."""

ROUTING_TABLE = {
    "stimulus_integrity": {"risk": "P0", "tier": "high-reasoning", "reason": "Prevents false PASS from driver/monitor bugs"},
    "memory_integrity":   {"risk": "P0", "tier": "high-reasoning", "reason": "Prevents shared-image preload and read-response blind spots"},
    "mutation_qual":      {"risk": "P0", "tier": "high-reasoning", "reason": "Verifies checker/SVA kill capability"},
    "directed_edge":      {"risk": "P1", "tier": "medium",         "reason": "Constructs cycle-accurate abort/watchdog/subnormal edges"},
    "python_oracle":      {"risk": "P1", "tier": "medium",         "reason": "Independent arithmetic cross-checking"},
    "regression_triage":  {"risk": "P2", "tier": "fast",           "reason": "Log parsing and Markdown evidence summarization"},
}


def route_task(task_kind):
    return ROUTING_TABLE.get(task_kind, {"risk": "P2", "tier": "fast", "reason": "Default triage"})

#!/usr/bin/env python3
"""Small standard-library tests for the benchmark response parsers."""

import importlib.util
import pathlib
import unittest


ROOT = pathlib.Path(__file__).resolve().parent


def load(name: str, filename: str):
    spec = importlib.util.spec_from_file_location(name, ROOT / filename)
    if spec is None or spec.loader is None:
        raise RuntimeError(f"cannot load {filename}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


routing = load("routing_benchmark", "routing-benchmark.py")
matching = load("matching_benchmark", "matching-benchmark.py")


class ResponseParserTests(unittest.TestCase):
    def test_osrm_route(self):
        self.assertEqual(
            routing.parse_response("osrm", {"code": "Ok", "routes": [{"distance": 1200, "duration": 90}]}),
            (1.2, 1.5),
        )

    def test_valhalla_route(self):
        self.assertEqual(
            routing.parse_response("valhalla", {"trip": {"summary": {"length": 12.5, "time": 600}}}),
            (12.5, 10.0),
        )

    def test_no_route_is_not_success(self):
        self.assertIsNone(routing.parse_response("osrm", {"code": "NoRoute", "routes": []}))

    def test_table_unavailable_leg_is_skipped(self):
        body = {"durations": [[0, None], [None, 0]]}
        self.assertIsNone(matching.table_minutes(body, ["a", "b"], ["a", "b"]))


if __name__ == "__main__":
    unittest.main()

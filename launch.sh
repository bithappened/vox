#!/bin/bash
# Builds vox and runs it from source, from any folder. Does nothing while another vox runs:
# `make rerun` quits that one first.
cd "$(dirname "$0")" && exec make run

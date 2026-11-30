#!/bin/bash
find . -maxdepth 1 -type f -name '*.txt'| fzf --preview 'cat {}' --preview-window='right:60%:wrap'


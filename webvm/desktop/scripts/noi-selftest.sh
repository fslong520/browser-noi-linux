#!/bin/bash
# 浏览器内 NOI 桌面自检：显示编译器版本并做一次真实编译/运行。
export PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
export LANG=C.UTF-8
cd /root || exit 1

echo "=============================================="
echo " NOI Linux (Alpine i386, browser edition)"
echo "=============================================="
echo "arch        : $(uname -m)"
echo "gcc         : $(gcc --version | head -1)"
echo "g++         : $(g++ --version | head -1)"
echo "python3     : $(python3 --version 2>&1)"
echo "gdb         : $(command -v gdb)"
echo "vim         : $(vim --version | head -1)"
echo "----------------------------------------------"
cat > hello.cpp <<'CPP'
#include <iostream>
using namespace std;
int main() {
    int a, b;
    cin >> a >> b;
    cout << a + b << endl;
    return 0;
}
CPP
echo '$ g++ -O2 -std=gnu++14 -o hello hello.cpp'
if g++ -O2 -std=gnu++14 -o hello hello.cpp; then
    echo "BUILD OK"
    echo '$ echo "3 4" | ./hello'
    echo "3 4" | ./hello
else
    echo "BUILD FAILED"
fi
echo "----------------------------------------------"
echo "Try: vim hello.cpp / gcc / python3 / gdb"
echo "Files persist in /root (browser IndexedDB)"
sleep 100000

// NOI example: read two integers and print their sum.
// Build: g++ -O2 -std=gnu++14 -o hello hello.cpp
#include <iostream>
using namespace std;

int main() {
    int a, b;
    if (!(cin >> a >> b)) return 0;
    cout << a + b << endl;
    return 0;
}

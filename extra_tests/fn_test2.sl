import stdlib.sl
import libs/fn.sl

fn print(int x) {
    x puti cr
}

fn func1(int x){
    let number y = x + 1;
    y = y / 2;
    return y;
}

fn main(){
    print(func1(5))
}

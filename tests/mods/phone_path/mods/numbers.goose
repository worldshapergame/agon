// One checksum per kind of calculation, over 100,000 inputs. Phone and PC must print the same line.
import binary;
import math;

fn mix(h: u64, v: f64) -> u64 { (h ^ binary::bits_of_f64(v)) * 1099511628211 }

fn sweep<F>(name: u8[:]) {
    var h: u64 = 14695981039346656037;
    var s: i64 = 12345;
    for i in 100000 {
        s = (s * 1103515245 + 12345) % 2147483648;
        let a = (s as f64) / 2147483648.0 * 40.0 - 20.0;
        s = (s * 1103515245 + 12345) % 2147483648;
        let b = (s as f64) / 2147483648.0 * 9.0 + 0.001;
        h = mix(h, F(a, b));
    }
    print("number ", name, " ", h);
}

export fn mod_tick(n: i32) -> i64 {
    sweep("whole") { a, b => ((a * 1000.0) as i64 * 31 % 977 / 3) as f64 };
    sweep("add_mul_div") { a, b => a * b + a / b - b * 0.37 };
    sweep("sqrt") { a, b => sqrt(b) + sqrt(a * a + b) };
    sweep("floor_round") { a, b => floor(a * b) + round(a) };
    sweep("sin") { a, b => sin(a) };
    sweep("cos") { a, b => cos(a) };
    sweep("tan") { a, b => tan(a) };
    sweep("atan2") { a, b => atan2(a, b) };
    sweep("cbrt") { a, b => cbrt(a) };
    sweep("tanh") { a, b => tanh(a) };
    sweep("exp") { a, b => exp(a) };
    sweep("log") { a, b => log(b) };
    sweep("pow") { a, b => pow(b, a * 0.2) };
    return n;
}
fn main() {}

use std::collections::HashMap;
use std::f64::consts::{E, PI};

use super::ast::{format_clean_float, AngleMode, Expr, MathConst};
use super::numeric::eval_expr;

/// Double-precision complex number for complex arithmetic and polynomial root finding.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Complex64 {
    pub re: f64,
    pub im: f64,
}

impl Complex64 {
    pub const ZERO: Self = Self { re: 0.0, im: 0.0 };
    pub const ONE: Self = Self { re: 1.0, im: 0.0 };
    pub const I: Self = Self { re: 0.0, im: 1.0 };

    pub fn new(re: f64, im: f64) -> Self {
        Self { re, im }
    }

    pub fn from_real(re: f64) -> Self {
        Self { re, im: 0.0 }
    }

    pub fn add(self, o: Self) -> Self {
        Self::new(self.re + o.re, self.im + o.im)
    }

    pub fn sub(self, o: Self) -> Self {
        Self::new(self.re - o.re, self.im - o.im)
    }

    pub fn neg(self) -> Self {
        Self::new(-self.re, -self.im)
    }

    pub fn conj(self) -> Self {
        Self::new(self.re, -self.im)
    }

    pub fn mul(self, o: Self) -> Self {
        Self::new(
            self.re * o.re - self.im * o.im,
            self.re * o.im + self.im * o.re,
        )
    }

    pub fn div(self, o: Self) -> Result<Self, String> {
        let denom = o.re * o.re + o.im * o.im;
        if denom < 1e-30 {
            return Err("Divisao complexa por zero".to_string());
        }
        Ok(Self::new(
            (self.re * o.re + self.im * o.im) / denom,
            (self.im * o.re - self.re * o.im) / denom,
        ))
    }

    pub fn norm_sq(self) -> f64 {
        self.re * self.re + self.im * self.im
    }

    pub fn abs(self) -> f64 {
        self.re.hypot(self.im)
    }

    pub fn arg(self) -> f64 {
        self.im.atan2(self.re)
    }

    pub fn sqrt(self) -> Self {
        let r = self.abs();
        if r < 1e-30 {
            return Self::ZERO;
        }
        let re = ((r + self.re) * 0.5).max(0.0).sqrt();
        let im_abs = ((r - self.re) * 0.5).max(0.0).sqrt();
        let im = if self.im < 0.0 { -im_abs } else { im_abs };
        Self::new(re, im)
    }

    pub fn exp(self) -> Self {
        let e = self.re.exp();
        Self::new(e * self.im.cos(), e * self.im.sin())
    }

    pub fn ln(self) -> Result<Self, String> {
        let r = self.abs();
        if r < 1e-30 {
            return Err("Logaritmo complexo de zero indefinido".to_string());
        }
        Ok(Self::new(r.ln(), self.arg()))
    }

    pub fn powc(self, exp: Self) -> Result<Self, String> {
        if self.abs() < 1e-15 {
            if exp.im.abs() < 1e-12 && exp.re > 0.0 {
                return Ok(Self::ZERO);
            }
            if exp.abs() < 1e-12 {
                return Ok(Self::ONE);
            }
            return Err("Potencia de base zero com expoente nao positivo".to_string());
        }
        if exp.im.abs() < 1e-12 && (exp.re - exp.re.round()).abs() < 1e-12 && exp.re.abs() <= 20.0 {
            return Ok(self.powi(exp.re.round() as i32));
        }
        Ok(self.ln()?.mul(exp).exp())
    }

    pub fn powi(self, n: i32) -> Self {
        if n == 0 {
            return Self::ONE;
        }
        let mut base = if n < 0 {
            Self::ONE.div(self).unwrap_or(Self::ZERO)
        } else {
            self
        };
        let mut exp = n.unsigned_abs();
        let mut acc = Self::ONE;
        while exp > 0 {
            if exp & 1 == 1 {
                acc = acc.mul(base);
            }
            base = base.mul(base);
            exp >>= 1;
        }
        acc
    }

    pub fn sin(self) -> Self {
        Self::new(
            self.re.sin() * self.im.cosh(),
            self.re.cos() * self.im.sinh(),
        )
    }

    pub fn cos(self) -> Self {
        Self::new(
            self.re.cos() * self.im.cosh(),
            -self.re.sin() * self.im.sinh(),
        )
    }

    pub fn tan(self) -> Result<Self, String> {
        self.sin().div(self.cos())
    }

    pub fn sinh(self) -> Self {
        Self::new(
            self.re.sinh() * self.im.cos(),
            self.re.cosh() * self.im.sin(),
        )
    }

    pub fn cosh(self) -> Self {
        Self::new(
            self.re.cosh() * self.im.cos(),
            self.re.sinh() * self.im.sin(),
        )
    }

    pub fn tanh(self) -> Result<Self, String> {
        self.sinh().div(self.cosh())
    }
}

/// Evaluates an expression over C where `i` is the imaginary unit and `sqrt(-a)` is allowed.
pub fn eval_complex(expr: &Expr, angle_mode: AngleMode) -> Result<Complex64, String> {
    match expr {
        Expr::Num(n) => Ok(Complex64::from_real(*n)),
        Expr::Const(MathConst::Pi) => Ok(Complex64::from_real(PI)),
        Expr::Const(MathConst::E) => Ok(Complex64::from_real(E)),
        Expr::Const(MathConst::Inf) => Ok(Complex64::from_real(f64::INFINITY)),
        Expr::Var(name) => {
            if name == "i" {
                Ok(Complex64::I)
            } else {
                Err(format!("Variavel nao ligada em expressao complexa: {name}"))
            }
        }
        Expr::Neg(a) => Ok(eval_complex(a, angle_mode)?.neg()),
        Expr::Deg(a) => {
            let v = eval_complex(a, angle_mode)?;
            Ok(Complex64::new(v.re * PI / 180.0, v.im * PI / 180.0))
        }
        Expr::Add(a, b) => Ok(eval_complex(a, angle_mode)?.add(eval_complex(b, angle_mode)?)),
        Expr::Sub(a, b) => Ok(eval_complex(a, angle_mode)?.sub(eval_complex(b, angle_mode)?)),
        Expr::Mul(a, b) => Ok(eval_complex(a, angle_mode)?.mul(eval_complex(b, angle_mode)?)),
        Expr::Div(a, b) => eval_complex(a, angle_mode)?.div(eval_complex(b, angle_mode)?),
        Expr::Pow(a, b) => eval_complex(a, angle_mode)?.powc(eval_complex(b, angle_mode)?),
        Expr::Func(name, args) => eval_complex_func(name, args, angle_mode),
        _ => {
            // Fall back to real scalar evaluator if purely real construct (like sum/integral)
            let val = eval_expr(expr, &HashMap::new(), angle_mode)?;
            Ok(Complex64::from_real(val))
        }
    }
}

fn eval_complex_angle(arg: &Expr, angle_mode: AngleMode) -> Result<Complex64, String> {
    let val = eval_complex(arg, angle_mode)?;
    match arg {
        Expr::Deg(_) => Ok(val),
        _ if angle_mode == AngleMode::Deg => {
            Ok(Complex64::new(val.re * PI / 180.0, val.im * PI / 180.0))
        }
        _ => Ok(val),
    }
}

fn eval_complex_func(
    name: &str,
    args: &[Expr],
    angle_mode: AngleMode,
) -> Result<Complex64, String> {
    match name {
        "sin" if args.len() == 1 => Ok(eval_complex_angle(&args[0], angle_mode)?.sin()),
        "cos" if args.len() == 1 => Ok(eval_complex_angle(&args[0], angle_mode)?.cos()),
        "tan" if args.len() == 1 => eval_complex_angle(&args[0], angle_mode)?.tan(),
        "sinh" if args.len() == 1 => Ok(eval_complex(&args[0], angle_mode)?.sinh()),
        "cosh" if args.len() == 1 => Ok(eval_complex(&args[0], angle_mode)?.cosh()),
        "tanh" if args.len() == 1 => eval_complex(&args[0], angle_mode)?.tanh(),
        "exp" if args.len() == 1 => Ok(eval_complex(&args[0], angle_mode)?.exp()),
        "ln" if args.len() == 1 => eval_complex(&args[0], angle_mode)?.ln(),
        "log" if args.len() == 1 => {
            let z = eval_complex(&args[0], angle_mode)?.ln()?;
            Ok(Complex64::new(z.re / 10.0_f64.ln(), z.im / 10.0_f64.ln()))
        }
        "log" if args.len() == 2 => {
            let b = eval_complex(&args[0], angle_mode)?.ln()?;
            let z = eval_complex(&args[1], angle_mode)?.ln()?;
            z.div(b)
        }
        "log2" if args.len() == 1 => {
            let z = eval_complex(&args[0], angle_mode)?.ln()?;
            Ok(Complex64::new(z.re / 2.0_f64.ln(), z.im / 2.0_f64.ln()))
        }
        "sqrt" if args.len() == 1 => Ok(eval_complex(&args[0], angle_mode)?.sqrt()),
        "sqrt" if args.len() == 2 => {
            let z = eval_complex(&args[0], angle_mode)?;
            let n = eval_complex(&args[1], angle_mode)?;
            z.powc(Complex64::ONE.div(n)?)
        }
        "cbrt" if args.len() == 1 => {
            let z = eval_complex(&args[0], angle_mode)?;
            if z.im.abs() < 1e-12 && z.re < 0.0 {
                Ok(Complex64::from_real(-(-z.re).cbrt()))
            } else {
                z.powc(Complex64::from_real(1.0 / 3.0))
            }
        }
        "abs" if args.len() == 1 => Ok(Complex64::from_real(eval_complex(&args[0], angle_mode)?.abs())),
        "conj" if args.len() == 1 => Ok(eval_complex(&args[0], angle_mode)?.conj()),
        "re" | "real" if args.len() == 1 => {
            Ok(Complex64::from_real(eval_complex(&args[0], angle_mode)?.re))
        }
        "im" | "imag" if args.len() == 1 => {
            Ok(Complex64::from_real(eval_complex(&args[0], angle_mode)?.im))
        }
        "arg" if args.len() == 1 => {
            let a = eval_complex(&args[0], angle_mode)?.arg();
            let out = if angle_mode == AngleMode::Deg {
                a * 180.0 / PI
            } else {
                a
            };
            Ok(Complex64::from_real(out))
        }
        _ => Err(format!("Funcao complexa nao suportada: {name}")),
    }
}

/// Checks if expression uses imaginary unit `i` or complex-specific operations.
pub fn is_complex_expression(expr: &Expr) -> bool {
    let vars = expr.free_vars();
    if vars.iter().any(|v| v == "i") {
        return true;
    }
    contains_complex_func_or_negative_sqrt(expr)
}

fn contains_complex_func_or_negative_sqrt(expr: &Expr) -> bool {
    match expr {
        Expr::Func(name, args) => {
            if matches!(name.as_str(), "conj" | "re" | "real" | "im" | "imag" | "arg") {
                return true;
            }
            if name == "sqrt" && args.len() == 1 {
                if let Ok(v) = eval_expr(&args[0], &HashMap::new(), AngleMode::Rad) {
                    if v < 0.0 {
                        return true;
                    }
                }
            }
            args.iter().any(contains_complex_func_or_negative_sqrt)
        }
        Expr::Neg(a) | Expr::Deg(a) => contains_complex_func_or_negative_sqrt(a),
        Expr::Add(a, b) | Expr::Sub(a, b) | Expr::Mul(a, b) | Expr::Div(a, b) | Expr::Pow(a, b) => {
            contains_complex_func_or_negative_sqrt(a) || contains_complex_func_or_negative_sqrt(b)
        }
        _ => false,
    }
}

pub fn format_complex_string(c: Complex64) -> String {
    let re = if c.re.abs() < 1e-10 { 0.0 } else { c.re };
    let im = if c.im.abs() < 1e-10 { 0.0 } else { c.im };

    if im == 0.0 {
        return format_clean_float(re);
    }
    let im_mag = im.abs();
    let im_part = if (im_mag - 1.0).abs() < 1e-10 {
        "i".to_string()
    } else {
        format!("{}i", format_clean_float(im_mag))
    };

    if re == 0.0 {
        if im < 0.0 {
            format!("-{im_part}")
        } else {
            im_part
        }
    } else {
        let sign = if im < 0.0 { "-" } else { "+" };
        format!("{} {sign} {im_part}", format_clean_float(re))
    }
}

/// Finds all complex roots of a real polynomial `[c0, c1, ..., cn]` using Aberth-Ehrlich iteration.
pub fn poly_roots_complex(coeffs: &[f64]) -> Vec<Complex64> {
    let mut cs = coeffs.to_vec();
    while cs.len() > 1 && cs.last().is_some_and(|c| c.abs() < 1e-12) {
        cs.pop();
    }
    let n = cs.len().saturating_sub(1);
    if n == 0 {
        return Vec::new();
    }

    // Factor out x = 0 roots first for numerical stability
    let mut zero_roots = 0usize;
    while cs.len() > 1 && cs[0].abs() < 1e-12 {
        cs.remove(0);
        zero_roots += 1;
    }

    let deg = cs.len().saturating_sub(1);
    let mut roots = vec![Complex64::ZERO; zero_roots];
    if deg == 0 {
        return roots;
    }

    let lead = cs[deg];
    let monic: Vec<f64> = cs.iter().map(|c| c / lead).collect();
    // Cauchy bound for initial radius
    let max_coeff = monic[..deg]
        .iter()
        .map(|c| c.abs())
        .fold(0.0_f64, f64::max);
    let radius = (1.0 + max_coeff).min(50.0).max(0.5);

    let mut z: Vec<Complex64> = (0..deg)
        .map(|k| {
            let angle = (2.0 * PI * (k as f64) / (deg as f64)) + 0.37;
            let r = radius * (0.65 + 0.15 * ((k % 3) as f64));
            Complex64::new(r * angle.cos(), r * angle.sin())
        })
        .collect();

    for _iter in 0..400 {
        let mut max_step = 0.0_f64;
        for i in 0..deg {
            let (p, dp) = eval_poly_and_deriv(&monic, z[i]);
            if p.abs() < 1e-14 {
                continue;
            }
            if dp.abs() < 1e-20 {
                z[i] = z[i].add(Complex64::new(1e-5, 1.3e-5));
                continue;
            }
            let w = p.div(dp).unwrap_or(Complex64::ZERO);
            let mut sum_inv = Complex64::ZERO;
            for (j, &zj) in z.iter().enumerate() {
                if i != j {
                    let diff = z[i].sub(zj);
                    if diff.norm_sq() > 1e-28 {
                        if let Ok(inv) = Complex64::ONE.div(diff) {
                            sum_inv = sum_inv.add(inv);
                        }
                    }
                }
            }
            let denom = Complex64::ONE.sub(w.mul(sum_inv));
            let delta = w.div(denom).unwrap_or(w);
            z[i] = z[i].sub(delta);
            max_step = max_step.max(delta.abs());
        }
        if max_step < 1e-12 {
            break;
        }
    }

    for r in z {
        let re = if r.re.abs() < 1e-9 { 0.0 } else { r.re };
        let im = if r.im.abs() < 1e-7 { 0.0 } else { r.im };
        roots.push(Complex64::new(re, im));
    }

    roots.sort_by(|a, b| {
        a.im.abs()
            .partial_cmp(&b.im.abs())
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| a.re.partial_cmp(&b.re).unwrap_or(std::cmp::Ordering::Equal))
    });
    roots
}

fn eval_poly_and_deriv(monic: &[f64], z: Complex64) -> (Complex64, Complex64) {
    let n = monic.len() - 1;
    let mut p = Complex64::from_real(monic[n]);
    let mut dp = Complex64::ZERO;
    for &c in monic[..n].iter().rev() {
        dp = dp.mul(z).add(p);
        p = p.mul(z).add(Complex64::from_real(c));
    }
    (p, dp)
}

use std::collections::HashMap;
use std::f64::consts::PI;

use super::ast::{format_clean_float, AngleMode, Expr};
use super::numeric::eval_expr;
use super::steps::StepRecorder;

#[derive(Debug, Clone)]
pub struct CasGeoResult {
    pub latex: String,
    pub plain: String,
    pub numeric_value: Option<String>,
}

/// Evaluates planar, spatial, and analytic geometry functions with step-by-step derivations.
pub fn try_evaluate_geometry(
    expr: &Expr,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Option<Result<CasGeoResult, String>> {
    let Expr::Func(name, args) = expr else {
        return None;
    };
    let vars = HashMap::new();

    match name.as_str() {
        "dist" | "distance" => {
            if args.len() == 4 {
                let res = (|| {
                    let x1 = eval_expr(&args[0], &vars, angle_mode)?;
                    let y1 = eval_expr(&args[1], &vars, angle_mode)?;
                    let x2 = eval_expr(&args[2], &vars, angle_mode)?;
                    let y2 = eval_expr(&args[3], &vars, angle_mode)?;
                    let d = ((x2 - x1).powi(2) + (y2 - y1).powi(2)).sqrt();
                    let s = format_clean_float(d);
                    steps.push(
                        "Distancia Euclidiana 2D",
                        format!(
                            r"d = \sqrt{{({}-{})^2 + ({}-{})^2}} = {s}",
                            format_clean_float(x2),
                            format_clean_float(x1),
                            format_clean_float(y2),
                            format_clean_float(y1)
                        ),
                        "Aplicando o Teorema de Pitagoras no plano cartesiano",
                    );
                    Ok(CasGeoResult {
                        latex: format!("d = {s}"),
                        plain: format!("d = {s}"),
                        numeric_value: Some(s),
                    })
                })();
                Some(res)
            } else if args.len() == 6 {
                let res = (|| {
                    let x1 = eval_expr(&args[0], &vars, angle_mode)?;
                    let y1 = eval_expr(&args[1], &vars, angle_mode)?;
                    let z1 = eval_expr(&args[2], &vars, angle_mode)?;
                    let x2 = eval_expr(&args[3], &vars, angle_mode)?;
                    let y2 = eval_expr(&args[4], &vars, angle_mode)?;
                    let z2 = eval_expr(&args[5], &vars, angle_mode)?;
                    let d = ((x2 - x1).powi(2) + (y2 - y1).powi(2) + (z2 - z1).powi(2)).sqrt();
                    let s = format_clean_float(d);
                    steps.push(
                        "Distancia Euclidiana 3D",
                        format!("d = {s}"),
                        "Distancia entre dois pontos no espaco tridimensional",
                    );
                    Ok(CasGeoResult {
                        latex: format!("d = {s}"),
                        plain: format!("d = {s}"),
                        numeric_value: Some(s),
                    })
                })();
                Some(res)
            } else {
                Some(Err("dist requer 4 (2D) ou 6 (3D) coordenadas".to_string()))
            }
        }
        "midpoint" if args.len() == 4 => Some((|| {
            let x1 = eval_expr(&args[0], &vars, angle_mode)?;
            let y1 = eval_expr(&args[1], &vars, angle_mode)?;
            let x2 = eval_expr(&args[2], &vars, angle_mode)?;
            let y2 = eval_expr(&args[3], &vars, angle_mode)?;
            let mx = format_clean_float(0.5 * (x1 + x2));
            let my = format_clean_float(0.5 * (y1 + y2));
            let latex = format!("M = ({mx}, {my})");
            steps.push("Ponto medio 2D", latex.clone(), "Media aritmetica das coordenadas");
            Ok(CasGeoResult {
                latex: latex.clone(),
                plain: latex,
                numeric_value: Some(format!("({mx}, {my})")),
            })
        })()),
        "slope" if args.len() == 4 => Some((|| {
            let x1 = eval_expr(&args[0], &vars, angle_mode)?;
            let y1 = eval_expr(&args[1], &vars, angle_mode)?;
            let x2 = eval_expr(&args[2], &vars, angle_mode)?;
            let y2 = eval_expr(&args[3], &vars, angle_mode)?;
            if (x2 - x1).abs() < 1e-12 {
                return Err("Reta vertical: inclinacao indefinida".to_string());
            }
            let m = format_clean_float((y2 - y1) / (x2 - x1));
            steps.push(
                "Coeficiente angular",
                format!(r"m = \frac{{\Delta y}}{{\Delta x}} = {m}"),
                "Razao entre variacao vertical e horizontal",
            );
            Ok(CasGeoResult {
                latex: format!("m = {m}"),
                plain: format!("m = {m}"),
                numeric_value: Some(m),
            })
        })()),
        "pythagoras" | "hypot" if args.len() == 2 => Some((|| {
            let a = eval_expr(&args[0], &vars, angle_mode)?;
            let b = eval_expr(&args[1], &vars, angle_mode)?;
            let c = a.hypot(b);
            let s = format_clean_float(c);
            steps.push(
                "Teorema de Pitagoras",
                format!(r"c = \sqrt{{{}^2 + {}^2}} = {s}", format_clean_float(a), format_clean_float(b)),
                "Hipotenusa de triangulo retangulo",
            );
            Ok(CasGeoResult {
                latex: format!("c = {s}"),
                plain: format!("c = {s}"),
                numeric_value: Some(s),
            })
        })()),
        "area_circle" if args.len() == 1 => Some((|| {
            let r = eval_expr(&args[0], &vars, angle_mode)?;
            if r < 0.0 {
                return Err("Raio negativo".to_string());
            }
            let area = PI * r * r;
            let s = format_clean_float(area);
            steps.push(
                "Area do circulo",
                format!(r"A = \pi \cdot {}^2 = {s}", format_clean_float(r)),
                "Formula A = pi * r^2",
            );
            Ok(CasGeoResult {
                latex: format!("A = {s}"),
                plain: format!("A = {s}"),
                numeric_value: Some(s),
            })
        })()),
        "area_triangle" if args.len() == 2 => Some((|| {
            let b = eval_expr(&args[0], &vars, angle_mode)?;
            let h = eval_expr(&args[1], &vars, angle_mode)?;
            let area = 0.5 * b * h;
            let s = format_clean_float(area);
            steps.push(
                "Area do triangulo",
                format!(r"A = \frac{{{} \cdot {}}}{{2}} = {s}", format_clean_float(b), format_clean_float(h)),
                "Base vezes altura dividido por 2",
            );
            Ok(CasGeoResult {
                latex: format!("A = {s}"),
                plain: format!("A = {s}"),
                numeric_value: Some(s),
            })
        })()),
        "area_triangle_sides" | "heron" if args.len() == 3 => Some((|| {
            let a = eval_expr(&args[0], &vars, angle_mode)?;
            let b = eval_expr(&args[1], &vars, angle_mode)?;
            let c = eval_expr(&args[2], &vars, angle_mode)?;
            if a + b <= c || a + c <= b || b + c <= a {
                return Err("Lados nao formam um triangulo valido".to_string());
            }
            let p = 0.5 * (a + b + c);
            let area = (p * (p - a) * (p - b) * (p - c)).sqrt();
            let s = format_clean_float(area);
            steps.push(
                "Formula de Heron",
                format!(r"s = {}, \quad A = \sqrt{{s(s-a)(s-b)(s-c)}} = {s}", format_clean_float(p)),
                "Calculo pelo semiperimetro do triangulo",
            );
            Ok(CasGeoResult {
                latex: format!("A = {s}"),
                plain: format!("A = {s}"),
                numeric_value: Some(s),
            })
        })()),
        "area_rect" if args.len() == 2 => Some((|| {
            let w = eval_expr(&args[0], &vars, angle_mode)?;
            let h = eval_expr(&args[1], &vars, angle_mode)?;
            let s = format_clean_float(w * h);
            steps.push("Area do retangulo", format!("A = {s}"), "Largura x Altura");
            Ok(CasGeoResult {
                latex: format!("A = {s}"),
                plain: format!("A = {s}"),
                numeric_value: Some(s),
            })
        })()),
        "area_trapezoid" if args.len() == 3 => Some((|| {
            let big_b = eval_expr(&args[0], &vars, angle_mode)?;
            let small_b = eval_expr(&args[1], &vars, angle_mode)?;
            let h = eval_expr(&args[2], &vars, angle_mode)?;
            let s = format_clean_float(0.5 * (big_b + small_b) * h);
            steps.push("Area do trapezio", format!("A = {s}"), "((B + b) * h) / 2");
            Ok(CasGeoResult {
                latex: format!("A = {s}"),
                plain: format!("A = {s}"),
                numeric_value: Some(s),
            })
        })()),
        "vol_sphere" if args.len() == 1 => Some((|| {
            let r = eval_expr(&args[0], &vars, angle_mode)?;
            let s = format_clean_float((4.0 / 3.0) * PI * r.powi(3));
            steps.push("Volume da esfera", format!(r"V = \frac{{4}}{{3}} \pi r^3 = {s}"), "Volume esferico");
            Ok(CasGeoResult {
                latex: format!("V = {s}"),
                plain: format!("V = {s}"),
                numeric_value: Some(s),
            })
        })()),
        "vol_cylinder" if args.len() == 2 => Some((|| {
            let r = eval_expr(&args[0], &vars, angle_mode)?;
            let h = eval_expr(&args[1], &vars, angle_mode)?;
            let s = format_clean_float(PI * r * r * h);
            steps.push("Volume do cilindro", format!(r"V = \pi r^2 h = {s}"), "Area da base x altura");
            Ok(CasGeoResult {
                latex: format!("V = {s}"),
                plain: format!("V = {s}"),
                numeric_value: Some(s),
            })
        })()),
        "vol_cone" if args.len() == 2 => Some((|| {
            let r = eval_expr(&args[0], &vars, angle_mode)?;
            let h = eval_expr(&args[1], &vars, angle_mode)?;
            let s = format_clean_float((1.0 / 3.0) * PI * r * r * h);
            steps.push("Volume do cone", format!(r"V = \frac{{1}}{{3}} \pi r^2 h = {s}"), "Um terco do cilindro");
            Ok(CasGeoResult {
                latex: format!("V = {s}"),
                plain: format!("V = {s}"),
                numeric_value: Some(s),
            })
        })()),
        "vol_box" if args.len() == 3 => Some((|| {
            let a = eval_expr(&args[0], &vars, angle_mode)?;
            let b = eval_expr(&args[1], &vars, angle_mode)?;
            let c = eval_expr(&args[2], &vars, angle_mode)?;
            let s = format_clean_float(a * b * c);
            steps.push("Volume do paralelepipedo", format!("V = {s}"), "a * b * c");
            Ok(CasGeoResult {
                latex: format!("V = {s}"),
                plain: format!("V = {s}"),
                numeric_value: Some(s),
            })
        })()),
        "law_cosines" if args.len() == 3 => Some((|| {
            let a = eval_expr(&args[0], &vars, angle_mode)?;
            let b = eval_expr(&args[1], &vars, angle_mode)?;
            let rad = match &args[2] {
                Expr::Deg(inner) => eval_expr(inner, &vars, angle_mode)? * PI / 180.0,
                _ => {
                    let v = eval_expr(&args[2], &vars, angle_mode)?;
                    if angle_mode == AngleMode::Deg { v * PI / 180.0 } else { v }
                }
            };
            let c = (a * a + b * b - 2.0 * a * b * rad.cos()).max(0.0).sqrt();
            let s = format_clean_float(c);
            steps.push(
                "Lei dos Cossenos",
                format!(r"c = \sqrt{{a^2 + b^2 - 2ab\cos\theta}} = {s}"),
                "Calculo do terceiro lado usando angulo compreendido",
            );
            Ok(CasGeoResult {
                latex: format!("c = {s}"),
                plain: format!("c = {s}"),
                numeric_value: Some(s),
            })
        })()),
        "law_sines" if args.len() == 3 => Some((|| {
            let a = eval_expr(&args[0], &vars, angle_mode)?;
            let rad_alpha = match &args[1] {
                Expr::Deg(inner) => eval_expr(inner, &vars, angle_mode)? * PI / 180.0,
                _ => {
                    let v = eval_expr(&args[1], &vars, angle_mode)?;
                    if angle_mode == AngleMode::Deg { v * PI / 180.0 } else { v }
                }
            };
            let rad_beta = match &args[2] {
                Expr::Deg(inner) => eval_expr(inner, &vars, angle_mode)? * PI / 180.0,
                _ => {
                    let v = eval_expr(&args[2], &vars, angle_mode)?;
                    if angle_mode == AngleMode::Deg { v * PI / 180.0 } else { v }
                }
            };
            if rad_alpha.sin().abs() < 1e-12 {
                return Err("sin(alpha) nulo na Lei dos Senos".to_string());
            }
            let b = a * rad_beta.sin() / rad_alpha.sin();
            let s = format_clean_float(b);
            steps.push(
                "Lei dos Senos",
                format!(r"b = a \frac{{\sin\beta}}{{\sin\alpha}} = {s}"),
                "Proporcao entre lados e senos dos angulos opostos",
            );
            Ok(CasGeoResult {
                latex: format!("b = {s}"),
                plain: format!("b = {s}"),
                numeric_value: Some(s),
            })
        })()),
        "line_intersect" if args.len() == 4 => Some((|| {
            let m1 = eval_expr(&args[0], &vars, angle_mode)?;
            let b1 = eval_expr(&args[1], &vars, angle_mode)?;
            let m2 = eval_expr(&args[2], &vars, angle_mode)?;
            let b2 = eval_expr(&args[3], &vars, angle_mode)?;
            if (m1 - m2).abs() < 1e-12 {
                return Err("Retas paralelas: sem intersecao unica".to_string());
            }
            let x = (b2 - b1) / (m1 - m2);
            let y = m1 * x + b1;
            let sx = format_clean_float(x);
            let sy = format_clean_float(y);
            let latex = format!("P = ({sx}, {sy})");
            steps.push("Intersecao de retas", latex.clone(), "Igualando m1*x + b1 = m2*x + b2");
            Ok(CasGeoResult {
                latex: latex.clone(),
                plain: latex,
                numeric_value: Some(format!("({sx}, {sy})")),
            })
        })()),
        _ => None,
    }
}

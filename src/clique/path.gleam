// Path module - provides path interpolation for edges
//
// This module exposes a public API for computing positions along edge paths.

import clique/position.{
  type Position, Bottom, BottomLeft, BottomRight, Left, Right, Top, TopLeft,
  TopRight,
}
import gleam/float

// TYPES -----------------------------------------------------------------------

/// Opaque path type representing different edge shapes
pub opaque type Path {
  LinearPath(from: #(Float, Float), to: #(Float, Float))
  BezierPath(
    from: #(Float, Float),
    to: #(Float, Float),
    c1: #(Float, Float),
    c2: #(Float, Float),
  )
  StepPath(
    from: #(Float, Float),
    to: #(Float, Float),
    mid_x: Float,
    // Precomputed segment proportions for arc-length parameterization
    p1: Float,
    p2: Float,
  )
}

// CONSTRUCTORS ----------------------------------------------------------------

/// Create a linear path between two points
pub fn linear(from: #(Float, Float), to: #(Float, Float)) -> Path {
  LinearPath(from: from, to: to)
}

/// Create a bezier path between two points with anchor positions
pub fn bezier(
  from: #(Float, Float),
  from_pos: Position,
  to: #(Float, Float),
  to_pos: Position,
) -> Path {
  let curvature = 0.25

  let c1 =
    bezier_control_point(from.0, from.1, from_pos, to.0, to.1, curvature)
  let c2 =
    bezier_control_point(to.0, to.1, to_pos, from.0, from.1, curvature)

  BezierPath(from: from, to: to, c1: c1, c2: c2)
}

/// Create a step path (H → V → H) between two points
pub fn step(from: #(Float, Float), to: #(Float, Float)) -> Path {
  let mid_x = { from.0 +. to.0 } /. 2.0

  // Calculate segment lengths for arc-length parameterization
  let l1 = float.absolute_value(mid_x -. from.0)
  let l2 = float.absolute_value(to.1 -. from.1)
  let l3 = float.absolute_value(to.0 -. mid_x)
  let total = l1 +. l2 +. l3

  // Handle edge case where total length is 0
  let #(p1, p2) = case total <=. 0.0 {
    True -> #(0.33, 0.33)
    False -> #(l1 /. total, l2 /. total)
  }

  StepPath(from: from, to: to, mid_x: mid_x, p1: p1, p2: p2)
}

// INTERPOLATION ---------------------------------------------------------------

/// Get the point at parameter t ∈ [0, 1] along the path
pub fn point_at(path: Path, t: Float) -> #(Float, Float) {
  // Clamp t to [0, 1]
  let t = float.clamp(t, 0.0, 1.0)

  case path {
    LinearPath(from: from, to: to) -> linear_point_at(from, to, t)

    BezierPath(from: from, to: to, c1: c1, c2: c2) ->
      bezier_point_at(from, c1, c2, to, t)

    StepPath(from: from, to: to, mid_x: mid_x, p1: p1, p2: p2) ->
      step_point_at(from, to, mid_x, p1, p2, t)
  }
}

/// Get the midpoint of the path (t = 0.5)
pub fn midpoint(path: Path) -> #(Float, Float) {
  point_at(path, 0.5)
}

/// Compute the approximate length of the path
pub fn length(path: Path) -> Float {
  case path {
    LinearPath(from: from, to: to) -> distance(from, to)

    BezierPath(from: from, to: to, c1: c1, c2: c2) -> {
      // Approximate bezier length using chord and control polygon
      let chord = distance(from, to)
      let polygon = distance(from, c1) +. distance(c1, c2) +. distance(c2, to)
      { chord +. polygon } /. 2.0
    }

    StepPath(from: from, to: to, mid_x: mid_x, ..) -> {
      let l1 = float.absolute_value(mid_x -. from.0)
      let l2 = float.absolute_value(to.1 -. from.1)
      let l3 = float.absolute_value(to.0 -. mid_x)
      l1 +. l2 +. l3
    }
  }
}

// INTERNAL HELPERS ------------------------------------------------------------

fn linear_point_at(
  from: #(Float, Float),
  to: #(Float, Float),
  t: Float,
) -> #(Float, Float) {
  #(from.0 +. t *. { to.0 -. from.0 }, from.1 +. t *. { to.1 -. from.1 })
}

fn bezier_point_at(
  p0: #(Float, Float),
  c1: #(Float, Float),
  c2: #(Float, Float),
  p1: #(Float, Float),
  t: Float,
) -> #(Float, Float) {
  // Cubic bezier: P(t) = (1-t)³·P₀ + 3(1-t)²t·C₁ + 3(1-t)t²·C₂ + t³·P₁
  let one_minus_t = 1.0 -. t
  let one_minus_t_sq = one_minus_t *. one_minus_t
  let one_minus_t_cubed = one_minus_t_sq *. one_minus_t
  let t_sq = t *. t
  let t_cubed = t_sq *. t

  let b0 = one_minus_t_cubed
  let b1 = 3.0 *. one_minus_t_sq *. t
  let b2 = 3.0 *. one_minus_t *. t_sq
  let b3 = t_cubed

  #(
    b0 *. p0.0 +. b1 *. c1.0 +. b2 *. c2.0 +. b3 *. p1.0,
    b0 *. p0.1 +. b1 *. c1.1 +. b2 *. c2.1 +. b3 *. p1.1,
  )
}

fn step_point_at(
  from: #(Float, Float),
  to: #(Float, Float),
  mid_x: Float,
  p1: Float,
  p2: Float,
  t: Float,
) -> #(Float, Float) {
  // Step path has 3 segments:
  // S1: (from_x, from_y) → (mid_x, from_y)   [horizontal]
  // S2: (mid_x, from_y) → (mid_x, to_y)       [vertical]
  // S3: (mid_x, to_y) → (to_x, to_y)          [horizontal]

  case t <=. p1 {
    True -> {
      // Segment 1: horizontal from source
      let local_t = case p1 <=. 0.0 {
        True -> 0.0
        False -> t /. p1
      }
      #(from.0 +. local_t *. { mid_x -. from.0 }, from.1)
    }
    False ->
      case t <=. p1 +. p2 {
        True -> {
          // Segment 2: vertical
          let local_t = case p2 <=. 0.0 {
            True -> 0.0
            False -> { t -. p1 } /. p2
          }
          #(mid_x, from.1 +. local_t *. { to.1 -. from.1 })
        }
        False -> {
          // Segment 3: horizontal to target
          let p3 = 1.0 -. p1 -. p2
          let local_t = case p3 <=. 0.0 {
            True -> 1.0
            False -> { t -. p1 -. p2 } /. p3
          }
          #(mid_x +. local_t *. { to.0 -. mid_x }, to.1)
        }
      }
  }
}

fn bezier_control_point(
  from_x: Float,
  from_y: Float,
  from_position: Position,
  to_x: Float,
  to_y: Float,
  curvature: Float,
) -> #(Float, Float) {
  case from_position {
    TopLeft | Top | TopRight -> #(
      from_x,
      from_y -. bezier_control_point_offset(from_y -. to_y, curvature),
    )

    Right -> #(
      from_x +. bezier_control_point_offset(to_x -. from_x, curvature),
      from_y,
    )

    BottomLeft | Bottom | BottomRight -> #(
      from_x,
      from_y +. bezier_control_point_offset(to_y -. from_y, curvature),
    )

    Left -> #(
      from_x -. bezier_control_point_offset(from_x -. to_x, curvature),
      from_y,
    )
  }
}

fn bezier_control_point_offset(distance: Float, curvature: Float) -> Float {
  case distance >=. 0.0 {
    True -> 0.5 *. distance
    False -> curvature *. 25.0 *. sqrt(0.0 -. distance)
  }
}

fn distance(a: #(Float, Float), b: #(Float, Float)) -> Float {
  let dx = b.0 -. a.0
  let dy = b.1 -. a.1
  sqrt(dx *. dx +. dy *. dy)
}

@external(javascript, "./path.ffi.mjs", "sqrt")
fn sqrt(value: Float) -> Float

// Engine/src/dependencies/meshoptimizer/meshoptimizer.odin
//
// Odin bindings for zeux/meshoptimizer (MIT).
//   https://github.com/zeux/meshoptimizer
//
// Wraps a strict subset of the C++ API we use for the asset
// conversion pipeline:
//
//   - vertex cache reordering       (meshopt_optimizeVertexCache)
//   - vertex fetch / reindexing     (meshopt_optimizeVertexFetch)
//   - overdraw reordering           (meshopt_optimizeVertexFetchRemap)
//   - generate / remap vertex remap (meshopt_generateVertexRemap, _remap*)
//   - mesh simplification (LODs)    (meshopt_simplify, meshopt_simplifySloppy)
//   - triangle stripification       (meshopt_stripify)
//   - cache / fetch / overdraw stats (meshopt_analyze*)
//   - degenerate / duplicate prune  (meshopt_filterIndexBuffer)
//
// The C++ source under Engine/src/dependencies/meshoptimizer/src/*.cpp
// must be built into a static lib (meshoptimizer.lib on Windows) by
// rbs before this package is linked. See Project/rbs/asset_converter_build.odin.
//
// Vertex/index encoders (meshopt_encode*Buffer) are NOT wrapped here:
// the .bmesh format stores raw quantized data and lets the runtime
// renderer choose its own compression / GPU-friendly layout. We only
// use meshopt for analysis + reordering + LOD generation.
//
// Decoders (meshopt_decode*) ARE wrapped: the glTF importer needs them
// to read KHR_meshopt_compression buffer views.
//
// Meshlet builders (meshopt_buildMeshlets*) and remesher are also out
// of scope for v1; the .bmesh format is a classic vertex/index/anim
// container.

package meshoptimizer

import "core:c"

// ============================================================================
// Linking
// ============================================================================

when ODIN_OS == .Windows {
	// MSVC: link the prebuilt meshoptimizer.lib (built by rbs from the
	// vendored C++ source under meshoptimizer/src/*.cpp). The C++
	// runtime is provided by Odin automatically (no explicit import).
	@export
	foreign import meshoptlib "../meshoptimizer/meshoptimizer.lib"
} else when ODIN_OS == .Linux {
	@(require)
	foreign import stdcpp "system:stdc++"

	@export
	foreign import meshoptlib "libmeshoptimizer.a"
} else when ODIN_OS == .Darwin {
	@(require)
	foreign import stdcpp "system:c++"

	@export
	foreign import meshoptlib "libmeshoptimizer.a"
}

// ============================================================================
// Vertex remap / reindexing
// ============================================================================

// Stream describes one vertex attribute stream for the `*Multi` entry
// points. Mirrors `struct meshopt_Stream` byte-for-byte:
//
//   const void* data;
//   size_t size;
//   size_t stride;
Stream :: struct {
	data:   rawptr,
	size:   c.size_t,
	stride: c.size_t,
}

@(default_calling_convention = "c", link_prefix = "meshopt_")
foreign meshoptlib {
	// Generates a remap that maps each unique vertex (by raw byte
	// equality) to a new dense index. Returns the number of unique
	// vertices. `destination` must hold `vertex_count` entries.
	generateVertexRemap :: proc(
		destination: [^]u32,
		indices:      [^]u32,
		index_count:  c.size_t,
		vertices:     rawptr,
		vertex_count: c.size_t,
		vertex_size:  c.size_t,
	) -> c.size_t ---

	// Generates a remap across MULTIPLE attribute streams. Two vertices
	// are the same when every stream matches byte-for-byte. This is the
	// entry point the converter uses: it keeps positions, normals, UVs
	// and tangents in lockstep so a single remap cannot scramble them.
	// `streams` holds `stream_count` entries; `stream_count` must be
	// <= 16.
	generateVertexRemapMulti :: proc(
		destination: [^]u32,
		indices:     [^]u32,
		index_count: c.size_t,
		vertex_count: c.size_t,
		streams:     [^]Stream,
		stream_count: c.size_t,
	) -> c.size_t ---

	// Reorders vertex buffer in place according to `remap` (the table
	// returned by generateVertexRemap). Destination holds
	// `vertex_count * vertex_size` bytes.
	remapVertexBuffer :: proc(
		destination: rawptr,
		vertices:    rawptr,
		vertex_count: c.size_t,
		vertex_size: c.size_t,
		remap:       [^]u32,
	) ---

	// Rewrites an index buffer according to `remap`. Destination holds
	// `index_count` u32 entries.
	remapIndexBuffer :: proc(
		destination: [^]u32,
		indices:     [^]u32,
		index_count: c.size_t,
		remap:       [^]u32,
	) ---

	// Removes degenerate / duplicate triangles (byte-equality on the
	// first `vertex_size` bytes of each vertex). Returns the new
	// index count. Destination holds `index_count` u32 entries.
	filterIndexBuffer :: proc(
		destination: [^]u32,
		indices:     [^]u32,
		index_count: c.size_t,
		vertices:    rawptr,
		vertex_count: c.size_t,
		vertex_size:  c.size_t,
		vertex_stride: c.size_t,
	) -> c.size_t ---

	// Multi-stream variant of filterIndexBuffer. Duplicate triangles are
	// detected across every stream, so a triangle whose vertices differ
	// only in UVs is NOT dropped.
	filterIndexBufferMulti :: proc(
		destination: [^]u32,
		indices:     [^]u32,
		index_count: c.size_t,
		vertex_count: c.size_t,
		streams:     [^]Stream,
		stream_count: c.size_t,
	) -> c.size_t ---
}

// ============================================================================
// Vertex cache + fetch optimization
// ============================================================================

@(default_calling_convention = "c", link_prefix = "meshopt_")
foreign meshoptlib {
	// Reorders indices for GPU vertex cache locality.
	// Destination holds `index_count` u32 entries.
	optimizeVertexCache :: proc(
		destination: [^]u32,
		indices:     [^]u32,
		index_count: c.size_t,
		vertex_count: c.size_t,
	) ---

	// Reorders vertices + indices so the GPU can fetch consecutive
	// vertices from memory. Returns the new vertex count (some
	// unused vertices are dropped). Destination holds
	// `vertex_count * vertex_size` bytes.
	optimizeVertexFetch :: proc(
		destination: rawptr,
		indices:     [^]u32,
		index_count: c.size_t,
		vertices:    rawptr,
		vertex_count: c.size_t,
		vertex_size: c.size_t,
	) -> c.size_t ---

	// Same as optimizeVertexFetch but only emits the remap table; the
	// caller remaps vertex/index buffers separately.
	optimizeVertexFetchRemap :: proc(
		destination: [^]u32,
		indices:     [^]u32,
		index_count: c.size_t,
		vertex_count: c.size_t,
	) -> c.size_t ---

	// Reorders indices for overdraw. Operates on indices that have
	// already been processed by optimizeVertexCache.
	optimizeOverdraw :: proc(
		destination: [^]u32,
		indices:     [^]u32,
		index_count: c.size_t,
		vertex_positions: [^]f32,
		vertex_count: c.size_t,
		vertex_positions_stride: c.size_t,
		threshold: f32,
	) ---
}

// ============================================================================
// Simplification (LOD generation)
// ============================================================================

Simplify_Options :: enum u32 {
	None             = 0,
	LockBorder       = 1 << 0,
	Sparse           = 1 << 1,
	ErrorAbsolute    = 1 << 2,
	Prune            = 1 << 3,
	Regularize       = 1 << 4,
	Permissive       = 1 << 5,
	RegularizeLight  = 1 << 6,
}

@(default_calling_convention = "c", link_prefix = "meshopt_")
foreign meshoptlib {
	// Reduces triangle count while preserving mesh appearance.
	// Returns the new index count. Destination holds `index_count`
	// (NOT target_index_count) u32 entries -- worst-case capacity.
	// result_error is optional (may be nil).
	simplify :: proc(
		destination: [^]u32,
		indices:     [^]u32,
		index_count: c.size_t,
		vertex_positions: [^]f32,
		vertex_count: c.size_t,
		vertex_positions_stride: c.size_t,
		target_index_count: c.size_t,
		target_error: f32,
		options:     u32,
		result_error: [^]f32,
	) -> c.size_t ---

	// Faster, less accurate simplifier. It clusters vertices and always reduces,
	// which makes it the fallback for seam-heavy geometry the topology-aware
	// simplifier cannot touch. `vertex_lock` is optional (may be nil).
	simplifySloppy :: proc(
		destination: [^]u32,
		indices:     [^]u32,
		index_count: c.size_t,
		vertex_positions: [^]f32,
		vertex_count: c.size_t,
		vertex_positions_stride: c.size_t,
		vertex_lock: [^]u8,
		target_index_count: c.size_t,
		target_error: f32,
		result_error: [^]f32,
	) -> c.size_t ---

	// Attribute-aware simplifier. `vertex_attributes` points at an
	// interleaved buffer of `attribute_count` f32 values per vertex
	// (for example normal.xyz + uv.xy + tangent.xyz). `attribute_weights`
	// holds one weight per attribute; a higher weight makes the
	// simplifier preserve that attribute more aggressively.
	//
	// `vertex_lock` is an optional per-vertex lock mask (non-zero locks
	// the vertex). `result_error` is optional.
	simplifyWithAttributes :: proc(
		destination: [^]u32,
		indices:     [^]u32,
		index_count: c.size_t,
		vertex_positions: [^]f32,
		vertex_count: c.size_t,
		vertex_positions_stride: c.size_t,
		vertex_attributes: [^]f32,
		vertex_attributes_stride: c.size_t,
		attribute_weights: [^]f32,
		attribute_count: c.size_t,
		vertex_lock: [^]u8,
		target_index_count: c.size_t,
		target_error: f32,
		options:     u32,
		result_error: [^]f32,
	) -> c.size_t ---

	// Returns the absolute error scale for the given mesh; convert
	// between absolute and relative error metrics with this value.
	simplifyScale :: proc(
		vertex_positions: [^]f32,
		vertex_count: c.size_t,
		vertex_positions_stride: c.size_t,
	) -> f32 ---
}

// ============================================================================
// Tangent generation
// ============================================================================

// Tangent_Options mirrors `meshopt_TangentX`.
Tangent_Options :: enum u32 {
	Compatible   = 1 << 0, // MikkTSpace-compatible weighting / fallbacks
	Zero_Fallback = 1 << 1, // zero tangents for degenerate-only vertices
}

@(default_calling_convention = "c", link_prefix = "meshopt_")
foreign meshoptlib {
	// Computes PER-CORNER tangents from positions, normals and UVs.
	// `result` must hold `index_count * 4` f32 (one tangent.xyz +
	// handedness w per CORNER, not per vertex). This is the current
	// meshoptimizer contract; the older per-vertex behaviour is gone.
	// The vertex streams may be interleaved through their strides.
	// `options` is a bitmask of Tangent_Options.
	generateTangents :: proc(
		result: [^]f32,
		indices: [^]u32,
		index_count: c.size_t,
		vertex_positions: [^]f32,
		vertex_count: c.size_t,
		vertex_positions_stride: c.size_t,
		vertex_normals: [^]f32,
		vertex_normals_stride: c.size_t,
		vertex_uvs: [^]f32,
		vertex_uvs_stride: c.size_t,
		options: u32,
	) ---
}

// ============================================================================
// Meshlets
// ============================================================================

// Meshlet mirrors `struct meshopt_Meshlet` byte-for-byte.
Meshlet :: struct {
	vertex_offset:   u32,
	triangle_offset: u32,
	vertex_count:    u32,
	triangle_count:  u32,
}

// Bounds mirrors `struct meshopt_Bounds`: a bounding sphere plus the normal
// cone the task shader's backface test uses.
Bounds :: struct {
	center:       [3]f32,
	radius:       f32,
	cone_apex:    [3]f32,
	cone_axis:    [3]f32,
	cone_cutoff:  f32,
	// 8-bit SNORM mirror of axis / cutoff (not used by the runtime).
	axis_s8:      [3]i8,
	cutoff_s8:    i8,
}

@(default_calling_convention = "c", link_prefix = "meshopt_")
foreign meshoptlib {
	// Splits the mesh into clusters of at most `max_vertices` vertices
	// and `max_triangles` triangles. Returns the number of meshlets.
	buildMeshlets :: proc(
		meshlets: [^]Meshlet,
		meshlet_vertices: [^]u32,
		meshlet_triangles: [^]u8,
		indices: [^]u32,
		index_count: c.size_t,
		vertex_positions: [^]f32,
		vertex_count: c.size_t,
		vertex_positions_stride: c.size_t,
		max_vertices: c.size_t,
		max_triangles: c.size_t,
		cone_weight: f32,
	) -> c.size_t ---

	// Upper bound on the number of meshlets for the given input.
	buildMeshletsBound :: proc(
		index_count: c.size_t,
		max_vertices: c.size_t,
		max_triangles: c.size_t,
	) -> c.size_t ---

	// Reorders the meshlet's vertices for GPU-local efficiency.
	optimizeMeshlet :: proc(
		meshlet_vertices: [^]u32,
		meshlet_triangles: [^]u8,
		triangle_count: c.size_t,
		vertex_count: c.size_t,
	) ---

	// Reorders the meshlet's vertices at a specific optimization level.
	optimizeMeshletLevel :: proc(
		meshlet_vertices: [^]u32,
		vertex_count: c.size_t,
		meshlet_triangles: [^]u8,
		triangle_count: c.size_t,
		level: c.int,
	) ---

	// Computes the bounding sphere and normal cone for one meshlet.
	// `meshlet_vertices` holds mesh-global vertex indices and
	// `meshlet_triangles` holds u8 indices into that array.
	computeMeshletBounds :: proc(
		meshlet_vertices: [^]u32,
		meshlet_triangles: [^]u8,
		triangle_count: c.size_t,
		vertex_positions: [^]f32,
		vertex_count: c.size_t,
		vertex_positions_stride: c.size_t,
	) -> Bounds ---
}

// ============================================================================
// Stripification
// ============================================================================

@(default_calling_convention = "c", link_prefix = "meshopt_")
foreign meshoptlib {
	// Converts a triangle list to a triangle strip (restart index or
	// degenerate triangles stitch adjacent strips). Returns the new
	// index count. `restart_index` of 0 uses degenerates.
	stripify :: proc(
		destination: [^]u32,
		indices:     [^]u32,
		index_count: c.size_t,
		vertex_count: c.size_t,
		restart_index: u32,
	) -> c.size_t ---

	stripifyBound :: proc(index_count: c.size_t) -> c.size_t ---
}

// ============================================================================
// Analysis
// ============================================================================

Vertex_Cache_Statistics :: struct {
	vertices_transformed: u32,
	warps_executed:       u32,
	acmr:                 f32, // transformed vertices / triangles
	atvr:                 f32, // transformed vertices / vertex_count
}

Vertex_Fetch_Statistics :: struct {
	bytes_fetched: u32,
	overfetch:     f32,
}

Overdraw_Statistics :: struct {
	pixels_covered: u32,
	pixels_shaded:  u32,
	overdraw:       f32,
}

@(default_calling_convention = "c", link_prefix = "meshopt_")
foreign meshoptlib {
	analyzeVertexCache :: proc(
		indices: [^]u32,
		index_count: c.size_t,
		vertex_count: c.size_t,
		cache_size: u32,
		warp_size: u32,
		primgroup_size: u32,
	) -> Vertex_Cache_Statistics ---

	analyzeVertexFetch :: proc(
		indices: [^]u32,
		index_count: c.size_t,
		vertex_count: c.size_t,
		vertex_size: c.size_t,
	) -> Vertex_Fetch_Statistics ---

	analyzeOverdraw :: proc(
		indices: [^]u32,
		index_count: c.size_t,
		vertex_positions: [^]f32,
		vertex_count: c.size_t,
		vertex_positions_stride: c.size_t,
	) -> Overdraw_Statistics ---
}

// ============================================================================
// Decoding (KHR_meshopt_compression)
// ============================================================================

// decodeVertexBuffer decodes a meshopt-compressed vertex buffer. Returns
// 0 on success (the C API returns a negative error code otherwise).
@(default_calling_convention = "c", link_prefix = "meshopt_")
foreign meshoptlib {
	decodeVertexBuffer :: proc(
		destination: rawptr,
		vertex_count: c.size_t,
		vertex_size:  c.size_t,
		buffer:       [^]u8,
		buffer_size:  c.size_t,
	) -> c.int ---

	decodeIndexBuffer :: proc(
		destination: rawptr,
		index_count: c.size_t,
		index_size:  c.size_t,
		buffer:      [^]u8,
		buffer_size: c.size_t,
	) -> c.int ---

	decodeIndexSequence :: proc(
		destination: rawptr,
		index_count: c.size_t,
		index_size:  c.size_t,
		buffer:      [^]u8,
		buffer_size: c.size_t,
	) -> c.int ---

	// In-place vertex filters for the KHR_meshopt_compression filters.
	decodeFilterOct  :: proc(buffer: rawptr, count: c.size_t, stride: c.size_t) ---
	decodeFilterQuat :: proc(buffer: rawptr, count: c.size_t, stride: c.size_t) ---
	decodeFilterExp  :: proc(buffer: rawptr, count: c.size_t, stride: c.size_t) ---
	decodeFilterColor :: proc(buffer: rawptr, count: c.size_t, stride: c.size_t) ---
}

// ============================================================================
// Constants
// ============================================================================

// Cache size used for vertex cache analysis on modern desktop GPUs.
DEFAULT_CACHE_SIZE  :: u32(16)
// Warp size used for vertex cache analysis on modern GPUs.
DEFAULT_WARP_SIZE   :: u32(32)
// Conservative overestimate for stripify output size (1.5x).
STRIPIFY_OVERHEAD   :: f32(1.5)

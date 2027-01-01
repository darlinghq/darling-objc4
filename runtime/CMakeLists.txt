project(objc4)

cmake_minimum_required(VERSION 3.13)
enable_language(C CXX ASM)

add_compile_options(
	-Wno-unused-command-line-argument
)

if(COMMAND cmake_policy)
	cmake_policy(SET CMP0003 NEW)
	cmake_policy(SET CMP0005 NEW)
endif(COMMAND cmake_policy)

add_definitions(-D__STDC_NO_ATOMICS__)

# Override DEBUG CFLAGS because -O0 has been triggering strange bugs
set(CMAKE_C_FLAGS_DEBUG "-ggdb")
set(CMAKE_CXX_FLAGS_DEBUG "-ggdb")

set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} -nostdinc -O2 -D__DARWIN_UNIX03 -fPIC -fblocks -fobjc-legacy-dispatch -fvisibility-inlines-hidden -fstrict-aliasing -fno-delete-null-pointer-checks")
# The language standard is set per runtime below
set(CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS} -nostdinc -nostdinc++ -O2 -D__DARWIN_UNIX03 -fPIC -fblocks -fobjc-legacy-dispatch \
			-fno-rtti -fno-exceptions -Wno-c++11-narrowing -fvisibility-inlines-hidden -Wno-invalid-offsetof -Wno-deprecated-objc-isa-usage \
			-Wno-cast-of-sel-type -Wstrict-aliasing=2 -Wstrict-overflow=4 -fstrict-aliasing -fno-delete-null-pointer-checks")

add_definitions(-DOBJC_NO_GC)
add_definitions(-DTARGET_OS_IPHONE=0 -DOS_OBJECT_USE_OBJC=0 -D_LIBCPP_VISIBLE="")

# Two runtimes make one libobjc. This directory is objc4-951.7, for the 64-bit slices. It has no
# 32-bit Mac runtime any more, so the i386 and ppc slices are built from ../legacy (objc4-818.2).
set(objc_legacy_dir ${CMAKE_CURRENT_SOURCE_DIR}/../legacy)

# The SDK's <objc/...> headers are those of 951.7. The legacy runtime has to see its own.
set(objc_legacy_include ${CMAKE_CURRENT_BINARY_DIR}/legacy-include)
file(MAKE_DIRECTORY ${objc_legacy_include}/objc)
file(GLOB objc_legacy_headers ${objc_legacy_dir}/*.h ${objc_legacy_dir}/OldClasses.subproj/*.h)
foreach(header ${objc_legacy_headers})
	get_filename_component(header_name ${header} NAME)
	file(CREATE_LINK ${header} ${objc_legacy_include}/objc/${header_name} SYMBOLIC)
endforeach()

set(objc_common_SRCS
	maptable.mm
	hashtable2.mm
	NSObject.mm
	objc-accessors.mm
	objc-auto.mm
	objc-block-trampolines.mm
	objc-cache.mm
	objc-class.mm
	objc-errors.mm
	objc-exception.mm
	objc-file.mm
	objc-initialize.mm
	objc-layout.mm
	objc-loadmethod.mm
	objc-load.mm
	objc-lockdebug.mm
	objc-opt.mm
	objc-os.mm
	objc-references.mm
	objc-runtime.mm
	objc-runtime-new.mm
	objc-sel.mm
	objc-sync.mm
	objc-typeencoding.mm
	objc-weak.mm
	objc-zalloc.mm
	Object.mm
	Protocol.mm
	objc-sel-table.S
)

set(objc_legacy_SRCS ${objc_common_SRCS}
	objc-cache-old.mm
	objc-class-old.mm
	objc-file-old.mm
	objc-runtime-old.mm
	objc-sel-old.mm
	objc-sel-set.mm
	objc-blocktramps-i386.S
	Messengers.subproj/objc-msg-i386.S
)
list(TRANSFORM objc_legacy_SRCS PREPEND ${objc_legacy_dir}/)

set(objc_64_SRCS ${objc_common_SRCS}
	objc-magicsel.m
	objc-blocktramps-arm64.S
	objc-blocktramps-x86_64.S
	retain-release-helpers-arm64.S
	Messengers.subproj/objc-msg-arm64.S
	Messengers.subproj/objc-msg-x86_64.S
)

set(objc_OBJECTS "")

darling_archs(objc_archs_32 32BIT_ONLY)
if (objc_archs_32)
	add_darling_object_library(objc_legacy_obj 32BIT_ONLY ${objc_legacy_SRCS})
	target_include_directories(objc_legacy_obj BEFORE PRIVATE ${objc_legacy_include})
	target_include_directories(objc_legacy_obj PRIVATE ${objc_legacy_dir})
	target_compile_options(objc_legacy_obj PRIVATE $<$<COMPILE_LANGUAGE:CXX,OBJCXX>:-std=gnu++14>)
	list(APPEND objc_OBJECTS $<TARGET_OBJECTS:objc_legacy_obj>)
endif ()

darling_archs(objc_archs_64 64BIT_ONLY)
if (objc_archs_64)
	add_darling_object_library(objc_64_obj 64BIT_ONLY ${objc_64_SRCS})
	target_include_directories(objc_64_obj PRIVATE ${CMAKE_CURRENT_SOURCE_DIR})
	# as objc.xcodeproj
	target_compile_options(objc_64_obj PRIVATE
		$<$<COMPILE_LANGUAGE:CXX,OBJCXX>:-std=gnu++20>
		-fno-objc-convert-messages-to-runtime-calls)
	# the superproject's option, from darling-dyld: dyld4 (dyld-1378) instead of dyld 852.2
	if (DARLING_DYLD4)
		target_compile_definitions(objc_64_obj PRIVATE DARLING_DYLD4)
	endif ()
	list(APPEND objc_OBJECTS $<TARGET_OBJECTS:objc_64_obj>)
endif ()

# Each slice's link gets the objects of the other runtime too, which it skips
set(objc_LINK_FLAGS "")
if (objc_archs_32 AND objc_archs_64)
	set(objc_LINK_FLAGS "-Wl,-no_arch_warnings")
endif ()

set(DYLIB_INSTALL_NAME "/usr/lib/libobjc.A.dylib")
set(DYLIB_COMPAT_VERSION "1.0.0")
set(DYLIB_CURRENT_VERSION "228.0.0")
# The ppc slice (opt-in, see cmake/darling_ppc.cmake) uses the legacy (not __OBJC2__) runtime, as the i386 slice does
set(objc_ppc_SRCS ${objc_legacy_SRCS})
list(FILTER objc_ppc_SRCS EXCLUDE REGEX "\\.S$")
list(APPEND objc_ppc_SRCS ${objc_legacy_dir}/Messengers.subproj/objc-msg-ppc.s)

add_circular(objc FAT PPC PPC_STRICT
	PPC_SOURCES ${objc_ppc_SRCS}
	PPC_INCLUDE_DIRECTORIES ${objc_legacy_include} ${objc_legacy_dir}
	# as in the other slices (CMAKE_C_FLAGS above): the runtime tests for nil with member functions called on it
	# (objc_object::isTaggedPointerOrNil() is `!this` without tagged pointers), which the compiler must not drop
	PPC_OPTIONS -fno-delete-null-pointer-checks
	# no C++ exceptions or run-time type information in the C++ code, as the other slices (CMAKE_CXX_FLAGS above)
		-fno-exceptions -fno-rtti
	PPC_LINK_OPTIONS -sectalign __DATA __objc_data 0x1000 -rename_section __DATA __mod_init_func __DATA __objc_init_func
	# libSystem too: its initializer has to run before the one of libobjc, so libobjc has to depend on it (the other
	# slices do through libc++)
	PPC_SIBLINGS system system_kernel system_c system_malloc system_pthread platform system_dyld compiler_rt keymgr macho unwind
		system_blocks system_m
	OBJECTS ${objc_OBJECTS}
	LINK_FLAGS "${objc_LINK_FLAGS}"
	SIBLINGS system_c system_malloc system_dyld system_blocks unwind system_m macho platform system_kernel system_pthread compiler_rt libdispatch_shared system_darwin
	DEPENDENCIES cxx cxxabi
)
target_link_options(objc PRIVATE
	-Wl,-sectalign,__DATA,__objc_data,0x1000
	"-Wl,-interposable_list,${CMAKE_CURRENT_SOURCE_DIR}/../interposable.txt"

	# not listed anywhere in Apple's project, and there's no `__mod_init_func` or `__objc_init_func` sections in the `libobjc` bundled with macOS,
	# but it's necessary for libobjc to initialize it's own C++ globals before the runtime is initialized.
	# dyld goes by the section type, so it still runs them again later; builds with optimization have none in the 64-bit slices.
	-Wl,-rename_section,__DATA,__mod_init_func,__DATA,__objc_init_func

	"-Wl,-unexported_symbols_list,${CMAKE_CURRENT_SOURCE_DIR}/../unexported_symbols"
)
set_target_properties(objc PROPERTIES OUTPUT_NAME "objc.A")
InstallSymlink("libobjc.A.dylib" "${CMAKE_INSTALL_PREFIX}/libexec/darling/usr/lib/libobjc.dylib")

set(DYLIB_INSTALL_NAME "/usr/lib/libobjc-trampolines.dylib")
set(DYLIB_COMPAT_VERSION "1.0.0")
set(DYLIB_CURRENT_VERSION "228.0.0")
add_darling_library(objc-trampolines
	dummy.c # necessary to trick CMake into creating a dylib using only assembly files
	objc-blocktramps-arm.S
	objc-blocktramps-i386.S
	objc-blocktramps-x86_64.S
	objc-blocktramps-arm64.S
)
target_link_libraries(objc-trampolines PRIVATE
	system
)
target_link_options(objc-trampolines PRIVATE
	-Wl,-not_for_dyld_shared_cache
)

if (APPLE_ARCH_64BIT STREQUAL "arm64")
	# An arm64e process runs the shared cache's libobjc, which signs the block pointers it hands to the
	# trampolines (imp_implementationWithBlock) and dlopen()s this dylib. The arm64 trampolines branch to the
	# signed invoke pointer without authenticating it (arm64-asm.h: br), so the call faults. The same source
	# built with pointer authentication (TailCallBlockInvoke is braa) fixes it, so /usr/lib/libobjc-trampolines.dylib
	# is a fat file: the arm64 slice is the library built above, unchanged, and an arm64e slice is added.
	#
	# The arm64e slice is compiled as arm64 with pointer authentication of calls switched on, not with
	# -arch arm64e: clang stamps an arm64e object with a versioned-ABI subtype that the in-tree ld64 rejects, and the
	# object has no data, so nothing else needs arm64e. ld64 links it as arm64e with -force_cpusubtype_ALL, which stamps the
	# slice arm64e without a pointer authentication ABI version. Only -fptrauth-calls matters: the slice's one authenticated
	# instruction is the braa in TailCallBlockInvoke.
	add_library(objc-trampolines-arm64e-obj OBJECT objc-blocktramps-arm64.S)
	set_property(TARGET objc-trampolines-arm64e-obj APPEND_STRING PROPERTY COMPILE_FLAGS
		" -B ${CMAKE_BINARY_DIR}/src/external/cctools-port/cctools/misc/ -arch ${APPLE_ARCH_64BIT} -Xclang -fptrauth-calls")

	set(OBJC_TRAMPOLINES_ARM64E "${CMAKE_CURRENT_BINARY_DIR}/libobjc-trampolines-arm64e.dylib")
	set(OBJC_TRAMPOLINES_FAT "${CMAKE_CURRENT_BINARY_DIR}/libobjc-trampolines-fat.dylib")
	set(LIPO "${CMAKE_BINARY_DIR}/src/external/cctools-port/cctools/misc/lipo")

	add_custom_command(OUTPUT ${OBJC_TRAMPOLINES_ARM64E}
		COMMAND ${CMAKE_C_COMPILER}
			-target ${APPLE_TARGET_TRIPLET_64BIT} -mmacosx-version-min=${CMAKE_OSX_DEPLOYMENT_TARGET}
			-shared -nostdlib -arch arm64e
			-fuse-ld=${CMAKE_BINARY_DIR}/src/external/cctools-port/cctools/ld64/src/${APPLE_TARGET_TRIPLET_64BIT}-ld
			-B ${CMAKE_BINARY_DIR}/src/external/cctools-port/cctools/ld64/src/
			-Wl,-dylib_install_name,${DYLIB_INSTALL_NAME}
			-Wl,-compatibility_version,${DYLIB_COMPAT_VERSION}
			-Wl,-current_version,${DYLIB_CURRENT_VERSION}
			-Wl,-not_for_dyld_shared_cache
			-Wl,-force_cpusubtype_ALL
			$<TARGET_OBJECTS:objc-trampolines-arm64e-obj>
			-o ${OBJC_TRAMPOLINES_ARM64E}
		DEPENDS objc-trampolines-arm64e-obj ${APPLE_TARGET_TRIPLET_64BIT}-ld
		COMMAND_EXPAND_LISTS
		VERBATIM)

	add_custom_command(OUTPUT ${OBJC_TRAMPOLINES_FAT}
		COMMAND ${LIPO} -create $<TARGET_FILE:objc-trampolines> ${OBJC_TRAMPOLINES_ARM64E} -output ${OBJC_TRAMPOLINES_FAT}
		DEPENDS objc-trampolines ${OBJC_TRAMPOLINES_ARM64E} lipo
		VERBATIM)
	add_custom_target(objc-trampolines-fat ALL DEPENDS ${OBJC_TRAMPOLINES_FAT})

	install(TARGETS objc DESTINATION libexec/darling/usr/lib)
	install(FILES ${OBJC_TRAMPOLINES_FAT} DESTINATION libexec/darling/usr/lib RENAME libobjc-trampolines.dylib)
else ()
	install(TARGETS objc objc-trampolines DESTINATION libexec/darling/usr/lib)
endif ()

#pragma once
#include "godot/gdextension_interface.h"

#include <algorithm>
#include <cstdint>
#include <vector>
#include <stdexcept>

namespace {

using Int = GDExtensionInt;
using Word = std::int32_t;
using Packet = std::vector<Word>;
constexpr auto packed = GDEXTENSION_VARIANT_TYPE_PACKED_INT32_ARRAY;
constexpr auto integer = GDEXTENSION_VARIANT_TYPE_INT;
constexpr auto scene = GDEXTENSION_INITIALIZATION_SCENE;
constexpr Int fingerprint = OASIS_CATALOG_SHA60; // first 15 hex digits of catalog.hpp SHA-256
static_assert(sizeof(void*)==8 && sizeof(int)==4 && sizeof(Int)==8);

// Builtin sizes and method hashes below come from the matching engine's
// extension_api.json (float_64). Godot constructs and destroys each value.
struct alignas(8) PackedStorage { unsigned char bytes[16]; };
struct Api {
    GDExtensionInterfaceClassdbRegisterExtensionClass5 add_class;
    GDExtensionInterfaceClassdbRegisterExtensionClassMethod add_method;
    GDExtensionInterfaceClassdbUnregisterExtensionClass remove_class;
    GDExtensionInterfaceStringNameNewWithLatin1Chars new_name;
    GDExtensionInterfaceStringNewWithLatin1Chars new_string;
    GDExtensionInterfaceVariantGetType type;
    GDExtensionInterfaceVariantDestroy destroy;
    GDExtensionInterfacePackedInt32ArrayOperatorIndex write;
    GDExtensionInterfacePackedInt32ArrayOperatorIndexConst read;
    GDExtensionPtrDestructor drop_name, drop_string, drop_array;
    GDExtensionPtrConstructor new_array;
    GDExtensionTypeFromVariantConstructorFunc to_array;
    GDExtensionVariantFromTypeConstructorFunc from_array, from_int;
    GDExtensionPtrBuiltInMethod size, resize;
};
Api api{};

struct alignas(8) Name {
    unsigned char data[8];
    explicit Name(const char* text) { api.new_name(data,text,false); }
    ~Name() { api.drop_name(data); }
    Name(const Name&) = delete;
    Name& operator=(const Name&) = delete;
};

Packet simulate(const Word*,Int);
bool resize(void* arr,Int n) noexcept {
    const void* args[]={&n};
    Int error=0;
    api.resize(arr,args,&error,1);
    return error==0;
}

// Do not retain a borrowed pointer after resize. The engine may alias the
// previous output and input. A zero-length result always means failure.
void resolve_ptr(void*,void*,const GDExtensionConstTypePtr* args,void* ret) noexcept {
    if(!ret) return;
    try {
        if(args && args[0]) {
            Int count=0;
            api.size(const_cast<void*>(args[0]),nullptr,&count,0);
            if(count>=2 && count<=OASIS_PACKET_LIMIT) {
                if(const Word* input=api.read(args[0],0)) {
                    const auto packet=simulate(input,count);
                    if(packet.empty()){resize(ret,0);return;}
                    if(resize(ret,static_cast<Int>(packet.size()))) {
                        if(auto* dst=api.write(ret,0)) {
                            std::copy(packet.begin(),packet.end(),dst);
                            return;
                        }
                    }
                }
            }
        }
    } catch(...) {
        // Invalid data or resolver failure must not cross the C ABI.
    }
    resize(ret,0);
}

void fingerprint_ptr(void*,void*,const GDExtensionConstTypePtr*,void* ret) noexcept {
    if(ret) *static_cast<Int*>(ret)=fingerprint;
}

bool validate(Int n, int expected, void* ret, GDExtensionCallError* error) noexcept {
    if(!ret || !error) return false;
    *error={GDEXTENSION_CALL_OK,0,0};
    if(n==expected) return true;
    *error={n<expected ? GDEXTENSION_CALL_ERROR_TOO_FEW_ARGUMENTS :
        GDEXTENSION_CALL_ERROR_TOO_MANY_ARGUMENTS,0,expected};
    return false;
}
void resolve_var(void*,void*,const GDExtensionConstVariantPtr* args,Int n,void* ret,GDExtensionCallError* error) noexcept {
    if(!validate(n,1,ret,error)) return;
    if(!args || !args[0] || api.type(args[0])!=packed) {
        *error={GDEXTENSION_CALL_ERROR_INVALID_ARGUMENT,0,packed};
        return;
    }
    PackedStorage input, output;
    api.to_array(&input,const_cast<void*>(args[0]));
    api.new_array(&output,nullptr);
    const void* raw[]={&input};
    resolve_ptr(nullptr,nullptr,raw,&output);
    api.destroy(ret);
    api.from_array(ret,&output);
    api.drop_array(&output);
    api.drop_array(&input);
}
void fingerprint_var(void*,void*,const GDExtensionConstVariantPtr*,Int n,void* ret,GDExtensionCallError* error) noexcept {
    if(!validate(n,0,ret,error)) return;
    Int result=fingerprint;
    api.destroy(ret);
    api.from_int(ret,&result);
}

void setup(void* lib,GDExtensionInitializationLevel level) noexcept {
    if(level!=scene) return;
    Name cls(OASIS_CLASS), parent("RefCounted");
    GDExtensionClassCreationInfo5 creation{};
    creation.is_abstract=true;
    creation.is_exposed=true;
    creation.create_instance_func=[](void*,GDExtensionBool)->void* { return nullptr; };
    creation.free_instance_func=[](void*,void*) {};
    creation.get_virtual_func=[](void*,const void*,uint32_t)->GDExtensionClassCallVirtual {return nullptr;};
    api.add_class(lib,cls.data,parent.data,&creation);

    Name empty(""), arg("packet"), method("resolve"), stamp("fingerprint");
    alignas(8) unsigned char hint[8];
    api.new_string(hint,"");
    GDExtensionPropertyInfo input{packed,arg.data,empty.data,0,hint,6};
    GDExtensionPropertyInfo output{packed,empty.data,empty.data,0,hint,6};
    auto meta=GDEXTENSION_METHOD_ARGUMENT_METADATA_NONE;
    GDExtensionClassMethodInfo fn{};
    fn.name=method.data;
    fn.call_func=resolve_var;
    fn.ptrcall_func=resolve_ptr;
    fn.method_flags=GDEXTENSION_METHOD_FLAG_NORMAL|GDEXTENSION_METHOD_FLAG_STATIC;
    fn.has_return_value=true;
    fn.return_value_info=&output;
    fn.argument_count=1;
    fn.arguments_info=&input;
    fn.arguments_metadata=&meta;
    api.add_method(lib,cls.data,&fn);

    output.type=integer;
    fn.name=stamp.data;
    fn.call_func=fingerprint_var;
    fn.ptrcall_func=fingerprint_ptr;
    fn.return_value_metadata=GDEXTENSION_METHOD_ARGUMENT_METADATA_INT_IS_INT64;
    fn.argument_count=0;
    fn.arguments_info=nullptr;
    fn.arguments_metadata=nullptr;
    api.add_method(lib,cls.data,&fn);
    api.drop_string(hint);
}
void teardown(void* lib,GDExtensionInitializationLevel level) noexcept {
    if(level!=scene) return;
    Name cls(OASIS_CLASS);
    api.remove_class(lib,cls.data);
}

template<class F> bool bind_proc(GDExtensionInterfaceGetProcAddress get, F& fn,const char* name) noexcept {
    fn=reinterpret_cast<F>(get(name));
    return fn!=nullptr;
}
} // namespace

extern "C" __declspec(dllexport) GDExtensionBool OASIS_ENTRY(
        GDExtensionInterfaceGetProcAddress get,GDExtensionClassLibraryPtr lib,GDExtensionInitialization* init) noexcept {
    if(!get || !lib || !init) return false;
    GDExtensionInterfaceGetGodotVersion version;
    if(!bind_proc(get,version,"get_godot_version")) return false;
    GDExtensionGodotVersion v{};
    version(&v);
    if(v.major!=4 || v.minor!=6 || v.patch!=2) return false;

    GDExtensionInterfaceVariantGetPtrDestructor drop;
    GDExtensionInterfaceVariantGetPtrConstructor construct;
    GDExtensionInterfaceGetVariantToTypeConstructor unpack;
    GDExtensionInterfaceGetVariantFromTypeConstructor pack;
    GDExtensionInterfaceVariantGetPtrBuiltinMethod method;
    if(!bind_proc(get,drop,"variant_get_ptr_destructor") ||
       !bind_proc(get,construct,"variant_get_ptr_constructor") ||
       !bind_proc(get,unpack,"get_variant_to_type_constructor") ||
       !bind_proc(get,pack,"get_variant_from_type_constructor") ||
       !bind_proc(get,method,"variant_get_ptr_builtin_method") ||
       !bind_proc(get,api.add_class,"classdb_register_extension_class5") ||
       !bind_proc(get,api.remove_class,"classdb_unregister_extension_class") ||
       !bind_proc(get,api.add_method,"classdb_register_extension_class_method") ||
       !bind_proc(get,api.new_name,"string_name_new_with_latin1_chars") ||
       !bind_proc(get,api.new_string,"string_new_with_latin1_chars") ||
       !bind_proc(get,api.type,"variant_get_type") ||
       !bind_proc(get,api.destroy,"variant_destroy") ||
       !bind_proc(get,api.read,"packed_int32_array_operator_index_const") ||
       !bind_proc(get,api.write,"packed_int32_array_operator_index")) return false;
    api.drop_name=drop(GDEXTENSION_VARIANT_TYPE_STRING_NAME);
    api.drop_string=drop(GDEXTENSION_VARIANT_TYPE_STRING);
    api.drop_array=drop(packed);
    api.new_array=construct(packed,0);
    api.to_array=unpack(packed);
    api.from_array=pack(packed);
    api.from_int=pack(integer);
    if(!api.drop_name || !api.drop_string || !api.drop_array || !api.new_array ||
       !api.to_array || !api.from_array || !api.from_int) return false;
    Name size("size"), resize_name("resize");
    api.size=method(packed,size.data,3173160232LL);
    api.resize=method(packed,resize_name.data,848867239);
    if(!api.size || !api.resize) return false;
    init->minimum_initialization_level=scene;
    init->userdata=lib;
    init->initialize=setup;
    init->deinitialize=teardown;
    return true;
}

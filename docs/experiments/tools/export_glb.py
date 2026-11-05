import bpy, sys, os
blend, dst, apply = sys.argv[-3], sys.argv[-2], sys.argv[-1] == '1'
bpy.ops.wm.open_mainfile(filepath=blend)
ob = bpy.data.objects.get('Figure') or bpy.data.objects['Muscles']; armob = bpy.data.objects['Armature']
bpy.ops.object.select_all(action='DESELECT'); ob.select_set(True); armob.select_set(True)
if bpy.data.objects.get('Skin'): bpy.data.objects['Skin'].select_set(True)
bpy.context.view_layer.objects.active = armob
bpy.ops.export_scene.gltf(filepath=dst, export_format='GLB', use_selection=True, export_apply=apply,
    export_attributes=True, export_skins=True, export_materials='NONE', export_normals=True,
    export_animations=False, export_extras=True, export_yup=True, export_texcoords=False,
    export_influence_nb=4, export_all_influences=False)
print('wrote', dst, os.path.getsize(dst) // 1024, 'KB')

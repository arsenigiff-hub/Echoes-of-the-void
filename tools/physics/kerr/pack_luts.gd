extends SceneTree
var source_dir := "res://.codex_qa/kerr/bank/"
const TARGET := "res://assetss/full_story/kerr/"
func _initialize(): run.call_deferred()
func run():
 for arg in OS.get_cmdline_user_args():
  if arg.begins_with("--source="):source_dir=arg.trim_prefix("--source=").trim_suffix("/")+"/"
 DirAccess.make_dir_recursive_absolute(TARGET)
 var source:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(source_dir+"manifest.json"))
 var output={"version":1,"spin":.9,"face_size":256,"banks":[]}
 for bank:Dictionary in source.banks:
  if str(bank.status).to_lower()!="ready":push_error("Unvalidated bank "+str(bank.id));quit(1);return
  var item={"id":str(bank.id),"observer_r":bank.observer_r,"observer_theta_degrees":bank.observer_theta_degrees}
  for field in ["escape","disk"]:
   var path=TARGET+str(bank.id)+"_"+field+".res"
   var bytes=FileAccess.get_file_as_bytes(source_dir+str(bank[field]))
   if bytes.size()!=768*512*8:push_error("Bad LUT "+str(bank.id));quit(1);return
   var image=Image.create_from_data(768,512,false,Image.FORMAT_RGBAH,bytes)
   if ResourceSaver.save(image,path,ResourceSaver.FLAG_COMPRESS)!=OK:quit(1);return
   item[field]=path
  output.banks.append(item)
 FileAccess.open("res://data/kerr_luts.json",FileAccess.WRITE).store_string(JSON.stringify(output,"\t"))
 print("KERR_BANK_PACKED ",output.banks.size())
 quit()

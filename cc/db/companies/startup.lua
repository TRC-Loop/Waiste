-- companies server: creates the waiste companies table and runs the editor on this computer
local CONFIG = {
  app = "dbapp",
  db = "waiste",
  table = "companies",
  columns = { "name", "owner", "industry", "location", "contact", "notes" },
  separator = ",",
  restartDelay = 2,
}

-- restarts the editor if it is closed or crashes
while true do
  shell.run(CONFIG.app, CONFIG.db, CONFIG.table, table.concat(CONFIG.columns, CONFIG.separator))
  sleep(CONFIG.restartDelay)
end

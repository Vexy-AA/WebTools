// BlueOS: if a ?file= param is present, fetch the .bin and hand it to load()
window.addEventListener("load", () => {
    const file_param = new URLSearchParams(window.location.search).get("file")
    if (!file_param) return
    loading_call(async () => {
        const response = await fetch(file_param)
        if (!response.ok) throw new Error("Failed to fetch log: " + response.status)
        await load(await response.arrayBuffer())
        document.title += " : " + decodeURIComponent(file_param.split("/").pop())
    })
})
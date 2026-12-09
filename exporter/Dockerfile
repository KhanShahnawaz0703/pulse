#checkov:skip=CKV_DOCKER_2:your reason here
FROM python:3.13-slim                             
# B1: the Python version your Lambda uses
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY exporter.py .                                        
# B2: your code file
RUN useradd --create-home appuser
USER appuser                                          
# B3: who runs the app?
EXPOSE 8000                                       
# B4: which port does the exporter listen on?
CMD ["python", "exporter.py"]                             
# B5: the file to run
